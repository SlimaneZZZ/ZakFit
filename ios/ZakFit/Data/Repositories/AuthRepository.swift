import Foundation

protocol AuthRepository: Sendable {
    // Crée le compte sans ouvrir de session : l'API ne renvoie pas de jeton (US01).
    func register(
        firstName: String,
        lastName: String,
        email: String,
        password: String,
        passwordConfirmation: String
    ) async throws -> UserProfile
    // Enregistre le jeton dans le TokenStore. En cas d'échec, le jeton existant n'est pas touché.
    func logIn(email: String, password: String) async throws -> UserProfile
    // Efface le jeton (RG08). Il n'y a pas de route de déconnexion.
    func logOut() throws
}

struct APIAuthRepository: AuthRepository {
    private let client: APIClient
    private let tokenStore: any TokenStore
    private let currentTimeZone: @Sendable () -> String

    init(
        client: APIClient,
        tokenStore: any TokenStore,
        currentTimeZone: @escaping @Sendable () -> String = { TimeZone.current.identifier }
    ) {
        self.client = client
        self.tokenStore = tokenStore
        self.currentTimeZone = currentTimeZone
    }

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
            timeZone: currentTimeZone()
        )
        let response: ProfileResponse = try await client.send(.register(body))
        return response.profile
    }

    func logIn(email: String, password: String) async throws -> UserProfile {
        let body = LoginRequest(email: email, password: password, timeZone: currentTimeZone())
        let response: LoginResponse = try await client.send(.logIn(body))
        do {
            try tokenStore.saveToken(response.token)
        } catch {
            throw AppError.secureStorage
        }
        return response.user.profile
    }

    func logOut() throws {
        do {
            try tokenStore.deleteToken()
        } catch {
            throw AppError.secureStorage
        }
    }
}
