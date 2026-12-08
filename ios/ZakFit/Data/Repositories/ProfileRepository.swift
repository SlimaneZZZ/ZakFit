protocol ProfileRepository: Sendable {
    // Sert aussi à vérifier la session au lancement : un 401 a déjà effacé le jeton.
    func fetchProfile() async throws -> UserProfile
    // Lot Profil (jalon 3). Un champ nil n'est pas envoyé. 409 → .emailTaken.
    func updateProfile(firstName: String?, lastName: String?, email: String?) async throws -> UserProfile
    // 400 : mot de passe actuel faux, nouveau trop faible ou confirmation différente.
    func changePassword(current: String, new: String, confirmation: String) async throws
    // Fuseau de l'iPhone envoyé au lancement s'il diffère du profil (décision Q6).
    func updateTimeZone(_ identifier: String) async throws -> UserProfile
    // Suppression définitive (RG43). 400 → AppError.validation : mot de passe faux, la session continue.
    func deleteAccount(password: String) async throws
}

struct APIProfileRepository: ProfileRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func fetchProfile() async throws -> UserProfile {
        let response: ProfileResponse = try await client.send(.profile())
        return response.profile
    }

    func updateProfile(firstName: String?, lastName: String?, email: String?) async throws -> UserProfile {
        let body = UpdateProfileRequest(firstName: firstName, lastName: lastName, email: email)
        let response: ProfileResponse = try await client.send(.updateProfile(body))
        return response.profile
    }

    func changePassword(current: String, new: String, confirmation: String) async throws {
        let body = UpdatePasswordRequest(currentPassword: current, newPassword: new, newPasswordConfirmation: confirmation)
        _ = try await client.perform(.updatePassword(body))
    }

    func updateTimeZone(_ identifier: String) async throws -> UserProfile {
        let response: ProfileResponse = try await client.send(.updateTimeZone(UpdateTimeZoneRequest(timeZone: identifier)))
        return response.profile
    }

    func deleteAccount(password: String) async throws {
        _ = try await client.perform(.deleteAccount(PasswordConfirmationRequest(password: password)))
    }
}
