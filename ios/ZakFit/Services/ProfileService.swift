import Foundation

// Compte de l'utilisateur (lot Profil). Pendant la visite, toute écriture est refusée.
struct ProfileService {
    private let apiClient: APIClient
    // Le même Trousseau que l'APIClient : le jeton renvoyé par le changement de mot de passe y remplace l'ancien.
    private let keychain: KeychainService
    private let sessionStore: SessionStore?

    init(apiClient: APIClient, keychain: KeychainService, sessionStore: SessionStore? = nil) {
        self.apiClient = apiClient
        self.keychain = keychain
        self.sessionStore = sessionStore
    }

    // Sans session (aperçus SwiftUI), le Service se comporte comme pendant la visite.
    private var isGuest: Bool {
        get async { await sessionStore?.isGuest ?? true }
    }

    // Un champ nil n'est pas envoyé. 409 → .emailTaken.
    func updateProfile(firstName: String?, lastName: String?, email: String?) async throws -> UserProfile {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = UpdateProfileRequest(firstName: firstName, lastName: lastName, email: email)
        let response: ProfileResponse = try await apiClient.request(path: "/appios/profile", method: .patch, body: body, conflictReason: .emailTaken)
        return response.profile
    }

    // 400 : mot de passe actuel faux, nouveau trop faible ou confirmation différente.
    // 200 : l'API révoque les jetons émis avant (RG08) et renvoie un nouveau jeton, gardé dans le Trousseau :
    // la session continue sur cet appareil. Trousseau en panne : AppError.secureStorage (le mot de passe est changé).
    func changePassword(current: String, new: String, confirmation: String) async throws {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = UpdatePasswordRequest(currentPassword: current, newPassword: new, newPasswordConfirmation: confirmation)
        let response: LoginResponse = try await apiClient.request(path: "/appios/profile/password", method: .patch, body: body)
        do {
            try keychain.saveToken(response.token)
        } catch {
            throw AppError.secureStorage
        }
    }

    // Fuseau de l'iPhone envoyé au lancement s'il diffère du profil (décision Q6).
    func updateTimeZone(_ identifier: String) async throws -> UserProfile {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: ProfileResponse = try await apiClient.request(
            path: "/appios/profile/time-zone",
            method: .patch,
            body: UpdateTimeZoneRequest(timeZone: identifier)
        )
        return response.profile
    }

    // Suppression définitive (RG43). 400 → AppError.validation : mot de passe faux, la session continue.
    func deleteAccount(password: String) async throws {
        guard await !isGuest else { throw AppError.actionDenied }
        try await apiClient.perform(path: "/appios/profile", method: .delete, body: PasswordConfirmationRequest(password: password))
    }
}
