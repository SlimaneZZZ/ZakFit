import Foundation
import Testing
@testable import ZakFit

struct APIClientTests {
    @Test(arguments: [
        ("2026-12-04T09:15:00Z", 0.0),
        ("2026-12-04T09:15:00.250Z", 0.25),
    ])
    func decodesInstantsWithAndWithoutFractions(text: String, fraction: Double) async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: text, instant: text))
        let response: LoginResponse = try await api.client(tokenStore: InMemoryTokenStore())
            .send(.logIn(LoginRequest(email: "zak.leboss@example.com", password: "ZakFit2026", timeZone: "Europe/Paris")))

        // 2026-12-04T09:15:00Z
        let expected = Date(timeIntervalSince1970: 1_796_375_700 + fraction)
        #expect(response.expiresAt == expected)
        #expect(response.user.createdAt == expected)
    }

    @Test func protectedRouteSendsBearerToken() async throws {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        let tokenStore = InMemoryTokenStore(token: "jwt-123")
        let profile = try await APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore).fetchProfile()

        #expect(profile == .sample)
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path() == "/appios/profile")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt-123")
    }

    @Test func protectedRouteWithoutTokenFailsBeforeAnyRequest() async throws {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        await #expect(throws: AppError.unauthorized) {
            try await APIProfileRepository(client: api.client(tokenStore: InMemoryTokenStore()), tokenStore: InMemoryTokenStore()).fetchProfile()
        }
        #expect(api.requests.isEmpty)
    }

    @Test func unauthorizedOnProtectedRouteClearsToken() async throws {
        let api = StubAPI(status: 401, json: Fixtures.errorJSON("Session expirée. Reconnecte-toi."))
        let tokenStore = InMemoryTokenStore(token: "expired")
        await #expect(throws: AppError.unauthorized) {
            try await APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore).fetchProfile()
        }
        #expect(try tokenStore.readToken() == nil)
    }

    // Une nouvelle connexion, ou le changement de mot de passe, remplace le jeton pendant que la lecture est en route :
    // le 401 de l'ancien jeton n'efface pas le nouveau, et la lecture repart une fois avec lui.
    @Test func lateUnauthorizedKeepsTokenOfNewSessionAndRetriesTheRead() async throws {
        let tokenStore = InMemoryTokenStore(token: "old")
        let api = StubAPI { request in
            guard request.value(forHTTPHeaderField: "Authorization") == "Bearer new" else {
                try tokenStore.saveToken("new")
                return (401, Data(Fixtures.errorJSON("Session expirée. Reconnecte-toi.").utf8))
            }
            return (200, Data(Fixtures.profileJSON().utf8))
        }
        let profile = try await APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore).fetchProfile()

        #expect(profile == .sample)
        #expect(api.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer old", "Bearer new"])
        #expect(try tokenStore.readToken() == "new")
    }

    // Une écriture refusée avec un jeton remplacé n'est jamais rejouée, et le nouveau jeton reste.
    @Test func lateUnauthorizedWriteIsNotReplayed() async throws {
        let tokenStore = InMemoryTokenStore(token: "old")
        let api = StubAPI { _ in
            try tokenStore.saveToken("new")
            return (401, Data(Fixtures.errorJSON("Session expirée. Reconnecte-toi.").utf8))
        }
        await #expect(throws: AppError.unauthorized) {
            try await APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore)
                .updateTimeZone("Europe/Paris")
        }
        #expect(api.requests.count == 1)
        #expect(try tokenStore.readToken() == "new")
    }

    // Un 401 qui revient avec le jeton actuel n'est pas rejoué : la session se ferme comme avant.
    @Test func unauthorizedWithCurrentTokenIsNotRetried() async throws {
        let api = StubAPI(status: 401, json: Fixtures.errorJSON("Session expirée. Reconnecte-toi."))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        await #expect(throws: AppError.unauthorized) {
            try await APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore).fetchProfile()
        }
        #expect(api.requests.count == 1)
        #expect(try tokenStore.readToken() == nil)
    }

    // (a) 403 account_blocked sur /appios : texte de l'API gardé, jeton effacé.
    @Test func blockedAccountOnProtectedRouteKeepsReasonAndClearsToken() async throws {
        let reason = "Ton compte est bloqué jusqu'au 15/12/2026."
        let api = StubAPI(status: 403, json: Fixtures.errorJSON(reason, code: "account_blocked", blockedUntil: "2026-12-15"))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        await #expect(throws: AppError.forbidden(reason: reason)) {
            try await APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore).fetchProfile()
        }
        #expect(try tokenStore.readToken() == nil)
    }

    // Fiabilité, 403 lisible : le compte est reconnu au code, plus au texte. Un 403 « Ton compte est… » sans code
    // sur /appios met fin à la session (comme tout 403 de /appios) mais son texte n'est pas affiché.
    @Test func restrictionTextWithoutCodeIsNotDisplayed() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Ton compte est bloqué jusqu'au 15/12/2026."))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        await #expect(throws: AppError.forbidden(reason: nil)) {
            try await APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore).fetchProfile()
        }
        #expect(try tokenStore.readToken() == nil)
    }

    // (b) 403 « Ton compte est suspendu. » sans code sur /appios/foods : refus métier, la session continue.
    // Preuve que le texte n'est plus lu (avant, son préfixe mettait fin à la session).
    @Test func suspendedTextWithoutCodeOnFoodsIsActionDenied() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Ton compte est suspendu."))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        await #expect(throws: AppError.actionDenied) {
            _ = try await api.client(tokenStore: tokenStore).perform(foodsPatch)
        }
        #expect(try tokenStore.readToken() == "jwt")
    }

    // (c) 403 account_suspended sur /appios/foods : la session prend fin, avec le texte de l'API.
    @Test func suspendedCodeOnFoodsEndsSession() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Ton compte est suspendu.", code: "account_suspended"))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        await #expect(throws: AppError.forbidden(reason: "Ton compte est suspendu.")) {
            _ = try await api.client(tokenStore: tokenStore).perform(foodsPatch)
        }
        #expect(try tokenStore.readToken() == nil)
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
        let tokenStore = InMemoryTokenStore(token: "previous")
        let request = APIRequest.logIn(LoginRequest(email: "zak.leboss@example.com", password: "test", timeZone: "Europe/Paris"))
        await #expect(throws: expected) {
            _ = try await api.client(tokenStore: tokenStore).perform(request)
        }
        #expect(try tokenStore.readToken() == "previous")
    }

    @Test func errorResponseDecodesOptionalCodeAndBlockedUntil() throws {
        let full = try JSONDecoder().decode(ErrorResponse.self, from: Data(
            Fixtures.errorJSON("Ton compte est bloqué jusqu'au 15/12/2026.", code: "account_blocked", blockedUntil: "2026-12-15").utf8
        ))
        #expect(full.code == "account_blocked" && full.blockedUntil == "2026-12-15")
        let plain = try JSONDecoder().decode(ErrorResponse.self, from: Data(Fixtures.errorJSON("Séance introuvable.").utf8))
        #expect(plain.code == nil && plain.blockedUntil == nil && plain.reason == "Séance introuvable.")
    }

    private var foodsPatch: APIRequest {
        APIRequest(
            method: .patch,
            path: "/appios/foods/3f2b8c1e-7a4d-4e9b-9c21-5d6e8f0a1b2c",
            access: .authenticated,
            forbiddenMeaning: .actionDenied
        )
    }

    // I1 : sur /appios, un 403 d'une autre origine que AccountStatusMiddleware met fin à la session,
    // mais son texte n'est pas affiché (« Accès réservé aux administrateurs. ») : message du catalogue.
    @Test(arguments: [nil, "admin_only"])
    func otherForbiddenOnProtectedRouteClearsTokenWithoutApiText(code: String?) async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Accès réservé aux administrateurs.", code: code))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        await #expect(throws: AppError.forbidden(reason: nil)) {
            try await APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore).fetchProfile()
        }
        #expect(try tokenStore.readToken() == nil)
    }

    // I1 : un 403 métier (aliment de base en lecture seule) laisse la session ouverte,
    // avec un message du catalogue en français et en anglais, jamais le texte de l'API.
    @Test func businessForbiddenKeepsTokenAndUsesCatalogMessage() async throws {
        let reason = "Un aliment de base ne se modifie que dans le back-office."
        let api = StubAPI(status: 403, json: Fixtures.errorJSON(reason))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        let request = APIRequest(
            method: .patch,
            path: "/appios/foods/3f2b8c1e-7a4d-4e9b-9c21-5d6e8f0a1b2c",
            access: .authenticated,
            forbiddenMeaning: .actionDenied
        )
        await #expect(throws: AppError.actionDenied) {
            _ = try await api.client(tokenStore: tokenStore).perform(request)
        }
        #expect(try tokenStore.readToken() == "jwt")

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
        let tokenStore = InMemoryTokenStore(token: "previous")
        let request = APIRequest.logIn(LoginRequest(email: "zak.leboss@example.com", password: "ZakFit2026", timeZone: "Europe/Paris"))
        await #expect(throws: AppError.server) {
            _ = try await api.client(tokenStore: tokenStore).perform(request)
        }
        #expect(try tokenStore.readToken() == "previous")
    }

    @Test func gatekeeperForbiddenOnRegisterUsesCatalogMessage() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Unable to verify peer"))
        let request = APIRequest.register(RegisterRequest(
            lastName: "LeBoss", firstName: "Zak", email: "zak.leboss@example.com",
            password: "ZakFit2026", passwordConfirmation: "ZakFit2026", adultDeclared: true, timeZone: "Europe/Paris"
        ))
        await #expect(throws: AppError.server) {
            _ = try await api.client(tokenStore: InMemoryTokenStore()).perform(request)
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

    @Test func unreadableTokenStoreThrowsSecureStorage() async throws {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        let tokenStore = InMemoryTokenStore(token: "jwt")
        tokenStore.failNextCalls(with: KeychainError(status: errSecInteractionNotAllowed))
        await #expect(throws: AppError.secureStorage) {
            try await APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore).fetchProfile()
        }
        #expect(api.requests.isEmpty)
    }

    @Test(arguments: [
        (400, AppError.validation(reason: "Raison")),
        (404, AppError.notFound),
        (409, AppError.conflict(reason: .other)),
        (422, AppError.server),
        (502, AppError.server),
    ])
    func statusMapsToAppError(status: Int, expected: AppError) {
        let request = APIRequest(method: .get, path: "/appios/profile", access: .authenticated)
        let error = APIClient.error(forStatus: status, data: Data(Fixtures.errorJSON("Raison").utf8), request: request)
        #expect(error == expected)
    }

    @Test func baseURLIsReadFromInfoPlist() throws {
        let url = try #require(APIClient.baseURL(in: .main))
        #expect(url.absoluteString == "http://localhost:8080")
    }
}
