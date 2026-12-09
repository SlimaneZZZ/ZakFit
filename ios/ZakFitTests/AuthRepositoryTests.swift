import Foundation
import Testing
@testable import ZakFit

struct AuthRepositoryTests {
    private func makeRepository(
        _ api: StubAPI,
        tokenStore: InMemoryTokenStore = InMemoryTokenStore(),
        timeZone: String = "Europe/Paris"
    ) -> APIAuthRepository {
        APIAuthRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore, currentTimeZone: { timeZone })
    }

    private func register(with repository: APIAuthRepository) async throws -> UserProfile {
        try await repository.register(
            firstName: "Zak",
            lastName: "LeBoss",
            email: "zak.leboss@example.com",
            password: "ZakFit2026",
            passwordConfirmation: "ZakFit2026"
        )
    }

    @Test func registerSends201BodyWithoutTokenAndReturnsProfile() async throws {
        let api = StubAPI(status: 201, json: Fixtures.profileJSON())
        let tokenStore = InMemoryTokenStore()
        let profile = try await register(with: makeRepository(api, tokenStore: tokenStore, timeZone: "America/Montreal"))

        #expect(profile == .sample)
        #expect(try tokenStore.readToken() == nil)
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/auth/register")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let body = try request.jsonBody()
        #expect(body["adultDeclared"] as? Bool == true)
        #expect(body["timeZone"] as? String == "America/Montreal")
        #expect(body["passwordConfirmation"] as? String == "ZakFit2026")
    }

    @Test func registerWithTakenEmailThrowsEmailTaken() async throws {
        let api = StubAPI(status: 409, json: Fixtures.errorJSON("Cet email est déjà utilisé."))
        await #expect(throws: AppError.conflict(reason: .emailTaken)) {
            try await register(with: makeRepository(api))
        }
    }

    @Test(arguments: ["2026-12-04T09:15:00Z", "2026-12-04T09:15:00.000Z"])
    func logInDecodesResponseAndSavesToken(expiresAt: String) async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: expiresAt, instant: expiresAt))
        let tokenStore = InMemoryTokenStore()
        let profile = try await makeRepository(api, tokenStore: tokenStore)
            .logIn(email: "zak.leboss@example.com", password: "ZakFit2026")

        #expect(profile == .sample)
        #expect(try tokenStore.readToken() == "jwt-from-api")
        let request = try #require(api.requests.first)
        #expect(request.url?.path() == "/auth/login")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func logInSendsDeviceTimeZone() async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: "2026-12-04T09:15:00Z"))
        let tokenStore = InMemoryTokenStore()
        // Sans fuseau imposé, le dépôt lit celui de l'appareil.
        let repository = APIAuthRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore)
        _ = try await repository.logIn(email: "zak.leboss@example.com", password: "ZakFit2026")

        let body = try #require(api.requests.first).jsonBody()
        #expect(body["timeZone"] as? String == TimeZone.current.identifier)
        #expect(body["email"] as? String == "zak.leboss@example.com")
    }

    @Test func logInWithWrongPasswordThrowsInvalidCredentialsAndKeepsToken() async throws {
        let api = StubAPI(status: 401, json: Fixtures.errorJSON("Email ou mot de passe incorrect."))
        let tokenStore = InMemoryTokenStore(token: "previous-token")
        await #expect(throws: AppError.invalidCredentials) {
            try await makeRepository(api, tokenStore: tokenStore).logIn(email: "zak.leboss@example.com", password: "faux")
        }
        #expect(try tokenStore.readToken() == "previous-token")
    }

    @Test func logInToBlockedAccountThrowsForbiddenWithReason() async throws {
        let reason = "Ton compte est bloqué jusqu'au 15/12/2026."
        let api = StubAPI(status: 403, json: Fixtures.errorJSON(reason, code: "account_blocked", blockedUntil: "2026-12-15"))
        let tokenStore = InMemoryTokenStore()
        await #expect(throws: AppError.forbidden(reason: reason)) {
            try await makeRepository(api, tokenStore: tokenStore).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
        #expect(try tokenStore.readToken() == nil)
    }

    // Sonde P6 : le 403 de connexion (compte suspendu) garde le texte de l'API et ne touche pas le jeton existant.
    @Test func logInToSuspendedAccountKeepsExistingToken() async throws {
        let reason = "Ton compte est suspendu."
        let api = StubAPI(status: 403, json: Fixtures.errorJSON(reason, code: "account_suspended"))
        let tokenStore = InMemoryTokenStore(token: "previous")
        await #expect(throws: AppError.forbidden(reason: reason)) {
            try await makeRepository(api, tokenStore: tokenStore).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
        #expect(try tokenStore.readToken() == "previous")
    }

    @Test func tooManyRequestsThrowsTooManyRequests() async throws {
        let api = StubAPI(status: 429, json: Fixtures.errorJSON("Trop de tentatives. Réessaie plus tard."))
        await #expect(throws: AppError.tooManyRequests) {
            try await makeRepository(api).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
    }

    @Test func serverErrorThrowsServer() async throws {
        let api = StubAPI(status: 500, json: Fixtures.errorJSON("Something went wrong."))
        await #expect(throws: AppError.server) {
            try await makeRepository(api).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
    }

    @Test func unreadableSuccessThrowsServer() async throws {
        let api = StubAPI(status: 200, json: "<html>")
        let tokenStore = InMemoryTokenStore()
        await #expect(throws: AppError.server) {
            try await makeRepository(api, tokenStore: tokenStore).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
        #expect(try tokenStore.readToken() == nil)
    }

    @Test func networkDownThrowsNetwork() async throws {
        let api = StubAPI { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: AppError.network) {
            try await makeRepository(api).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
    }

    @Test func tokenThatCannotBeSavedThrowsSecureStorage() async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: "2026-12-04T09:15:00Z"))
        let tokenStore = InMemoryTokenStore()
        let repository = makeRepository(api, tokenStore: tokenStore)
        tokenStore.failNextCalls(with: KeychainError(status: errSecInteractionNotAllowed))
        await #expect(throws: AppError.secureStorage) {
            try await repository.logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
    }

    @Test func logOutDeletesToken() throws {
        let tokenStore = InMemoryTokenStore(token: "jwt")
        let api = StubAPI(status: 500, json: "{}")
        try makeRepository(api, tokenStore: tokenStore).logOut()
        #expect(try tokenStore.readToken() == nil)
        #expect(api.requests.isEmpty)
    }
}
