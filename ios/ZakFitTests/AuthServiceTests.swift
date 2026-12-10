import Foundation
import Testing
@testable import ZakFit

struct AuthServiceTests {
    private func makeService(
        _ api: StubAPI,
        keychain: KeychainService = StubAPI.keychain(token: nil)
    ) -> AuthService {
        AuthService(apiClient: api.client(keychain: keychain), keychain: keychain)
    }

    private func register(with service: AuthService) async throws -> UserProfile {
        try await service.register(
            firstName: "Zak",
            lastName: "LeBoss",
            email: "zak.leboss@example.com",
            password: "ZakFit2026",
            passwordConfirmation: "ZakFit2026"
        )
    }

    @Test func registerSends201BodyWithoutTokenAndReturnsProfile() async throws {
        let api = StubAPI(status: 201, json: Fixtures.profileJSON())
        let keychain = StubAPI.keychain(token: nil)
        let profile = try await register(with: makeService(api, keychain: keychain))

        #expect(profile == .sample)
        #expect(try keychain.readToken() == nil)
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/auth/register")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let body = try request.jsonBody()
        #expect(body["adultDeclared"] as? Bool == true)
        #expect(body["timeZone"] as? String == TimeZone.current.identifier)
        #expect(body["passwordConfirmation"] as? String == "ZakFit2026")
    }

    @Test func registerWithTakenEmailThrowsEmailTaken() async throws {
        let api = StubAPI(status: 409, json: Fixtures.errorJSON("Cet email est déjà utilisé."))
        await #expect(throws: AppError.conflict(reason: .emailTaken)) {
            try await register(with: makeService(api))
        }
    }

    @Test(arguments: ["2026-12-04T09:15:00Z", "2026-12-04T09:15:00.000Z"])
    func logInDecodesResponseAndSavesToken(expiresAt: String) async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: expiresAt, instant: expiresAt))
        let keychain = StubAPI.keychain(token: nil)
        let profile = try await makeService(api, keychain: keychain)
            .logIn(email: "zak.leboss@example.com", password: "ZakFit2026")

        #expect(profile == .sample)
        #expect(try keychain.readToken() == "jwt-from-api")
        let request = try #require(api.requests.first)
        #expect(request.url?.path() == "/auth/login")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func logInSendsDeviceTimeZone() async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: "2026-12-04T09:15:00Z"))
        let keychain = StubAPI.keychain(token: nil)
        // Sans fuseau imposé, le Service lit celui de l'appareil.
        let service = AuthService(apiClient: api.client(keychain: keychain), keychain: keychain)
        _ = try await service.logIn(email: "zak.leboss@example.com", password: "ZakFit2026")

        let body = try #require(api.requests.first).jsonBody()
        #expect(body["timeZone"] as? String == TimeZone.current.identifier)
        #expect(body["email"] as? String == "zak.leboss@example.com")
    }

    @Test func logInWithWrongPasswordThrowsInvalidCredentialsAndKeepsToken() async throws {
        let api = StubAPI(status: 401, json: Fixtures.errorJSON("Email ou mot de passe incorrect."))
        let keychain = StubAPI.keychain(token: "previous-token")
        await #expect(throws: AppError.invalidCredentials) {
            try await makeService(api, keychain: keychain).logIn(email: "zak.leboss@example.com", password: "faux")
        }
        #expect(try keychain.readToken() == "previous-token")
    }

    @Test func logInToBlockedAccountThrowsForbiddenWithReason() async throws {
        let reason = "Ton compte est bloqué jusqu'au 15/12/2026."
        let api = StubAPI(status: 403, json: Fixtures.errorJSON(reason, code: "account_blocked", blockedUntil: "2026-12-15"))
        let keychain = StubAPI.keychain(token: nil)
        await #expect(throws: AppError.forbidden(reason: reason)) {
            try await makeService(api, keychain: keychain).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
        #expect(try keychain.readToken() == nil)
    }

    // Sonde P6 : le 403 de connexion (compte suspendu) garde le texte de l'API et ne touche pas le jeton existant.
    @Test func logInToSuspendedAccountKeepsExistingToken() async throws {
        let reason = "Ton compte est suspendu."
        let api = StubAPI(status: 403, json: Fixtures.errorJSON(reason, code: "account_suspended"))
        let keychain = StubAPI.keychain(token: "previous")
        await #expect(throws: AppError.forbidden(reason: reason)) {
            try await makeService(api, keychain: keychain).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
        #expect(try keychain.readToken() == "previous")
    }

    @Test func tooManyRequestsThrowsTooManyRequests() async throws {
        let api = StubAPI(status: 429, json: Fixtures.errorJSON("Trop de tentatives. Réessaie plus tard."))
        await #expect(throws: AppError.tooManyRequests) {
            try await makeService(api).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
    }

    @Test func serverErrorThrowsServer() async throws {
        let api = StubAPI(status: 500, json: Fixtures.errorJSON("Something went wrong."))
        await #expect(throws: AppError.server) {
            try await makeService(api).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
    }

    @Test func unreadableSuccessThrowsServer() async throws {
        let api = StubAPI(status: 200, json: "<html>")
        let keychain = StubAPI.keychain(token: nil)
        await #expect(throws: AppError.server) {
            try await makeService(api, keychain: keychain).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
        #expect(try keychain.readToken() == nil)
    }

    @Test func networkDownThrowsNetwork() async throws {
        let api = StubAPI { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: AppError.network) {
            try await makeService(api).logIn(email: "zak.leboss@example.com", password: "ZakFit2026")
        }
    }

    @Test func logOutDeletesToken() throws {
        let keychain = StubAPI.keychain(token: "jwt")
        let api = StubAPI(status: 500, json: "{}")
        try makeService(api, keychain: keychain).logOut()
        #expect(try keychain.readToken() == nil)
        #expect(api.requests.isEmpty)
    }
}
