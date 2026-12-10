import Foundation
import Testing
@testable import ZakFit

@MainActor
struct APIClientTests {
    @Test(arguments: [
        ("2026-12-04T09:15:00Z", 0.0),
        ("2026-12-04T09:15:00.250Z", 0.25),
    ])
    func decodesInstantsWithAndWithoutFractions(text: String, fraction: Double) async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: text, instant: text))
        let body = LoginRequest(email: "zak.leboss@example.com", password: "ZakFit2026", timeZone: "Europe/Paris")
        let response: LoginResponse = try await api.client(keychain: StubAPI.keychain(token: nil))
            .request(path: "/auth/login", method: .post, body: body)

        // 2026-12-04T09:15:00Z
        let expected = Date(timeIntervalSince1970: 1_796_375_700 + fraction)
        #expect(response.expiresAt == expected)
        #expect(response.user.createdAt == expected)
    }

    @Test func protectedRouteSendsBearerToken() async throws {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        let keychain = StubAPI.keychain(token: "jwt-123")
        let profile = try await AuthService(apiClient: api.client(keychain: keychain), keychain: keychain).profile()

        #expect(profile == .sample)
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path() == "/appios/profile")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt-123")
    }

    @Test func protectedRouteWithoutTokenFailsBeforeAnyRequest() async throws {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        await #expect(throws: AppError.unauthorized) {
            try await AuthService(apiClient: api.client(keychain: StubAPI.keychain(token: nil)), keychain: StubAPI.keychain(token: nil)).profile()
        }
        #expect(api.requests.isEmpty)
    }

    @Test func unauthorizedOnProtectedRouteClearsToken() async throws {
        let api = StubAPI(status: 401, json: Fixtures.errorJSON("Session expirée. Reconnecte-toi."))
        let keychain = StubAPI.keychain(token: "expired")
        await #expect(throws: AppError.unauthorized) {
            try await AuthService(apiClient: api.client(keychain: keychain), keychain: keychain).profile()
        }
        #expect(try keychain.readToken() == nil)
    }

    // Une nouvelle connexion, ou le changement de mot de passe, remplace le jeton pendant que la requête est en route :
    // le 401 de l'ancien jeton n'efface pas le nouveau. Rien n'est rejoué.
    @Test func lateUnauthorizedKeepsTokenOfNewSession() async throws {
        let keychain = StubAPI.keychain(token: "old")
        let api = StubAPI { _ in
            try keychain.saveToken("new")
            return (401, Data(Fixtures.errorJSON("Session expirée. Reconnecte-toi.").utf8))
        }
        await #expect(throws: AppError.unauthorized) {
            try await ProfileService(apiClient: api.client(keychain: keychain), keychain: keychain, sessionStore: api.session(keychain: keychain))
                .updateTimeZone("Europe/Paris")
        }
        #expect(api.requests.count == 1)
        #expect(try keychain.readToken() == "new")
    }

    // (a) 403 account_blocked sur /appios : texte de l'API gardé, jeton effacé.
    @Test func blockedAccountOnProtectedRouteKeepsReasonAndClearsToken() async throws {
        let reason = "Ton compte est bloqué jusqu'au 15/12/2026."
        let api = StubAPI(status: 403, json: Fixtures.errorJSON(reason, code: "account_blocked", blockedUntil: "2026-12-15"))
        let keychain = StubAPI.keychain(token: "jwt")
        await #expect(throws: AppError.forbidden(reason: reason)) {
            try await AuthService(apiClient: api.client(keychain: keychain), keychain: keychain).profile()
        }
        #expect(try keychain.readToken() == nil)
    }

    // Fiabilité, 403 lisible : le compte est reconnu au code, plus au texte. Un 403 « Ton compte est… » sans code
    // sur /appios met fin à la session (comme tout 403 de /appios) mais son texte n'est pas affiché.
    @Test func restrictionTextWithoutCodeIsNotDisplayed() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Ton compte est bloqué jusqu'au 15/12/2026."))
        let keychain = StubAPI.keychain(token: "jwt")
        await #expect(throws: AppError.forbidden(reason: nil)) {
            try await AuthService(apiClient: api.client(keychain: keychain), keychain: keychain).profile()
        }
        #expect(try keychain.readToken() == nil)
    }

    // (b) 403 « Ton compte est suspendu. » sans code sur /appios/foods : refus métier, la session continue.
    // Preuve que le texte n'est plus lu (avant, son préfixe mettait fin à la session).
    @Test func suspendedTextWithoutCodeOnFoodsIsActionDenied() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Ton compte est suspendu."))
        let keychain = StubAPI.keychain(token: "jwt")
        await #expect(throws: AppError.actionDenied) {
            try await api.client(keychain: keychain).perform(path: foodPath, method: .patch)
        }
        #expect(try keychain.readToken() == "jwt")
    }

    // (c) 403 account_suspended sur /appios/foods : la session prend fin, avec le texte de l'API.
    @Test func suspendedCodeOnFoodsEndsSession() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Ton compte est suspendu.", code: "account_suspended"))
        let keychain = StubAPI.keychain(token: "jwt")
        await #expect(throws: AppError.forbidden(reason: "Ton compte est suspendu.")) {
            try await api.client(keychain: keychain).perform(path: foodPath, method: .patch)
        }
        #expect(try keychain.readToken() == nil)
    }

    // (d) Connexion : un 403 avec code est un compte bloqué ou suspendu ; le même texte sans code est lu
    // comme un 403 inattendu (Gatekeeper), donc `.server`. Le jeton existant n'est jamais touché.
    @Test(arguments: [
        (Optional("account_blocked"), AppError.forbidden(reason: "Ton compte est bloqué.")),
        (Optional("account_suspended"), AppError.forbidden(reason: "Ton compte est bloqué.")),
        (nil, AppError.server),
        (Optional("admin_only"), AppError.server),
    ])
    func logInForbiddenIsReadFromCode(code: String?, expected: AppError) async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Ton compte est bloqué.", code: code))
        let keychain = StubAPI.keychain(token: "previous")
        let body = LoginRequest(email: "zak.leboss@example.com", password: "test", timeZone: "Europe/Paris")
        await #expect(throws: expected) {
            try await api.client(keychain: keychain).perform(path: "/auth/login", method: .post, body: body)
        }
        #expect(try keychain.readToken() == "previous")
    }

    @Test func errorResponseDecodesOptionalCodeAndBlockedUntil() throws {
        let full = try JSONDecoder().decode(ErrorResponse.self, from: Data(
            Fixtures.errorJSON("Ton compte est bloqué jusqu'au 15/12/2026.", code: "account_blocked", blockedUntil: "2026-12-15").utf8
        ))
        #expect(full.code == "account_blocked" && full.blockedUntil == "2026-12-15")
        let plain = try JSONDecoder().decode(ErrorResponse.self, from: Data(Fixtures.errorJSON("Séance introuvable.").utf8))
        #expect(plain.code == nil && plain.blockedUntil == nil && plain.reason == "Séance introuvable.")
    }

    private let foodPath = "/appios/foods/3f2b8c1e-7a4d-4e9b-9c21-5d6e8f0a1b2c"

    // I1 : sur /appios, un 403 d'une autre origine que AccountStatusMiddleware met fin à la session,
    // mais son texte n'est pas affiché (« Accès réservé aux administrateurs. ») : message du catalogue.
    @Test(arguments: [nil, "admin_only"])
    func otherForbiddenOnProtectedRouteClearsTokenWithoutApiText(code: String?) async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Accès réservé aux administrateurs.", code: code))
        let keychain = StubAPI.keychain(token: "jwt")
        await #expect(throws: AppError.forbidden(reason: nil)) {
            try await AuthService(apiClient: api.client(keychain: keychain), keychain: keychain).profile()
        }
        #expect(try keychain.readToken() == nil)
    }

    // I1 : un 403 métier (aliment de base en lecture seule) laisse la session ouverte,
    // avec un message du catalogue en français et en anglais, jamais le texte de l'API.
    @Test func businessForbiddenKeepsTokenAndUsesCatalogMessage() async throws {
        let reason = "Un aliment de base ne se modifie que dans le back-office."
        let api = StubAPI(status: 403, json: Fixtures.errorJSON(reason))
        let keychain = StubAPI.keychain(token: "jwt")
        await #expect(throws: AppError.actionDenied) {
            try await api.client(keychain: keychain).perform(path: foodPath, method: .patch)
        }
        #expect(try keychain.readToken() == "jwt")

        var french = AppError.actionDenied.message
        french.locale = Locale(identifier: "fr")
        var english = AppError.actionDenied.message
        english.locale = Locale(identifier: "en")
        #expect(String(localized: french) == "Tu ne peux pas faire cette action.")
        #expect(String(localized: english) == "You can't do this.")
    }

    // I1 : le 403 de Gatekeeper (« Unable to verify peer ») sur /auth n'affiche pas le texte anglais de l'API.
    @Test func gatekeeperForbiddenOnLogInUsesCatalogMessage() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Unable to verify peer"))
        let keychain = StubAPI.keychain(token: "previous")
        let body = LoginRequest(email: "zak.leboss@example.com", password: "ZakFit2026", timeZone: "Europe/Paris")
        await #expect(throws: AppError.server) {
            try await api.client(keychain: keychain).perform(path: "/auth/login", method: .post, body: body)
        }
        #expect(try keychain.readToken() == "previous")
    }

    @Test func gatekeeperForbiddenOnRegisterUsesCatalogMessage() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Unable to verify peer"))
        let body = RegisterRequest(
            lastName: "LeBoss", firstName: "Zak", email: "zak.leboss@example.com",
            password: "ZakFit2026", passwordConfirmation: "ZakFit2026", adultDeclared: true, timeZone: "Europe/Paris"
        )
        await #expect(throws: AppError.server) {
            try await api.client(keychain: StubAPI.keychain(token: nil)).perform(path: "/auth/register", method: .post, body: body)
        }
    }

    // I4 (sonde P5) : la session réelle est éphémère, sans cache, cookies ni identifiants enregistrés.
    @Test func liveSessionIsEphemeralWithoutCacheCookiesOrCredentials() {
        let configuration = APIClient.makeSession().configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
        #expect(configuration.httpCookieStorage == nil)
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.urlCredentialStorage == nil)
    }

    @Test(arguments: [
        (400, AppError.validation(reason: "Raison")),
        (404, AppError.notFound),
        (409, AppError.conflict(reason: .other)),
        (422, AppError.server),
        (502, AppError.server),
    ])
    func statusMapsToAppError(status: Int, expected: AppError) {
        let error = APIClient.error(forStatus: status, data: Data(Fixtures.errorJSON("Raison").utf8), path: "/appios/profile")
        #expect(error == expected)
    }

    @Test func baseURLIsReadFromInfoPlist() throws {
        let url = try #require(APIClient.baseURL(in: .main))
        #expect(url.absoluteString == "http://localhost:8080")
    }
}
