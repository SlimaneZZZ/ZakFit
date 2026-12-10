import Foundation

// Compte et jeton : inscription, connexion, déconnexion et lecture du profil.
// Appelé seulement par SessionStore, qui ne l'appelle jamais pendant la visite.
struct AuthService {
    private let apiClient: APIClient
    private let keychain: KeychainService

    init(apiClient: APIClient, keychain: KeychainService) {
        self.apiClient = apiClient
        self.keychain = keychain
    }

    // Crée le compte sans ouvrir de session : l'API ne renvoie pas de jeton (US01).
    func register(
        firstName: String,
        lastName: String,
        email: String,
        password: String,
        passwordConfirmation: String
    ) async throws -> UserProfile {
        let body = RegisterRequest(
            lastName: lastName,
            firstName: firstName,
            email: email,
            password: password,
            passwordConfirmation: passwordConfirmation,
            adultDeclared: true,
            timeZone: TimeZone.current.identifier
        )
        let response: ProfileResponse = try await apiClient.request(path: "/auth/register", method: .post, body: body, conflictReason: .emailTaken)
        return response.profile
    }

    // Garde le jeton dans le Trousseau. En cas d'échec, le jeton existant n'est pas touché.
    func logIn(email: String, password: String) async throws -> UserProfile {
        let body = LoginRequest(email: email, password: password, timeZone: TimeZone.current.identifier)
        let response: LoginResponse = try await apiClient.request(path: "/auth/login", method: .post, body: body)
        do {
            try keychain.saveToken(response.token)
        } catch {
            throw AppError.secureStorage
        }
        return response.user.profile
    }

    // Efface le jeton (RG08). Il n'y a pas de route de déconnexion.
    func logOut() throws {
        do {
            try keychain.deleteToken()
        } catch {
            throw AppError.secureStorage
        }
    }

    // Vérifie la session au lancement et au retour au premier plan : un 401 a déjà effacé le jeton.
    func profile() async throws -> UserProfile {
        let response: ProfileResponse = try await apiClient.request(path: "/appios/profile")
        return response.profile
    }
}
