import Foundation
import Synchronization
import Testing
@testable import ZakFit

// Session de l'app sur l'API simulée et un Trousseau propre au test : restauration au lancement,
// 401 et 403 qui ferment la session, déconnexion qui efface le jeton.
@MainActor
struct SessionStoreTests {
    private func makeSession(_ api: StubAPI, token: String? = "jwt") -> (SessionStore, KeychainService) {
        let keychain = StubAPI.keychain(token: token)
        return (api.session(keychain: keychain), keychain)
    }

    @Test func restoreWithoutTokenShowsWelcomeWithoutCallingTheAPI() async {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        let (session, _) = makeSession(api, token: nil)
        await session.restoreSession()
        #expect(!session.isRestoring)
        #expect(!session.isLoggedIn)
        #expect(session.authEntry == .welcome)
        #expect(api.requests.isEmpty)
    }

    // Compte neuf (ni consentement ni objectif) : la session s'ouvre sur le consentement.
    @Test func restoreWithValidTokenOpensTheSession() async {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        let (session, _) = makeSession(api)
        await session.restoreSession()
        #expect(session.user == .sample)
        #expect(session.needsConsent)
        #expect(!session.isGuest)
    }

    // Un 401 au lancement : le jeton est effacé et la connexion dit « session expirée ».
    @Test func restoreWithExpiredTokenShowsLogInAndClearsTheToken() async throws {
        let api = StubAPI(status: 401, json: Fixtures.errorJSON("Session expirée. Reconnecte-toi."))
        let (session, keychain) = makeSession(api)
        await session.restoreSession()
        #expect(!session.isLoggedIn)
        #expect(session.authEntry == .logIn(notice: .unauthorized))
        #expect(try keychain.readToken() == nil)
    }

    @Test func restoreOfBlockedAccountShowsTheReasonOfTheAPI() async {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Compte bloqué.", code: "account_blocked"))
        let (session, _) = makeSession(api)
        await session.restoreSession()
        guard case .logIn(notice: .forbidden(let reason)) = session.authEntry else {
            Issue.record("Attendu : connexion avec la raison du blocage, obtenu \(session.authEntry)")
            return
        }
        #expect(reason != nil)
    }

    // API arrêtée : ni connexion ni effacement, l'écran propose de réessayer.
    @Test func restoreWhenAPIIsDownOffersToRetry() async throws {
        let api = StubAPI(status: 500, json: "{}")
        let (session, keychain) = makeSession(api)
        await session.restoreSession()
        #expect(session.restoreError != nil)
        #expect(try keychain.readToken() == "jwt")
    }

    @Test func restoreDoesNotTrustTokenWhenPurgeFailed() async {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        let (session, _) = makeSession(api)
        await session.restoreSession(trustStoredToken: false)
        #expect(!session.isLoggedIn)
        #expect(api.requests.isEmpty)
    }

    // Un 401 reçu par un écran ferme la session ; une erreur réseau la laisse ouverte.
    @Test func unauthorizedFromAScreenEndsTheSession() async throws {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        let (session, keychain) = makeSession(api)
        await session.restoreSession()
        #expect(!session.handle(.network))
        #expect(session.isLoggedIn)
        #expect(session.handle(.unauthorized))
        #expect(!session.isLoggedIn)
        #expect(session.authEntry == .logIn(notice: .unauthorized))
        #expect(try keychain.readToken() == nil)
    }

    // Un 401 arrivé après la déconnexion (réponse tardive) ne change plus rien.
    @Test func errorAfterLogOutIsIgnored() async {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        let (session, _) = makeSession(api)
        await session.restoreSession()
        session.logout()
        #expect(!session.handle(.unauthorized))
        #expect(session.authEntry == .logIn(notice: nil))
    }

    // Retour au premier plan : un 401 du profil relu ferme la session (compte supprimé, jeton révoqué).
    @Test func refreshWithUnauthorizedEndsTheSession() async throws {
        let calls = Mutex(0)
        let api = StubAPI { _ in
            let call = calls.withLock { $0 += 1; return $0 }
            return call == 1 ? (200, Data(Fixtures.profileJSON().utf8)) : (401, Data(Fixtures.errorJSON("Session expirée.").utf8))
        }
        let (session, keychain) = makeSession(api)
        await session.restoreSession()
        #expect(session.isLoggedIn)
        await session.refresh()
        #expect(!session.isLoggedIn)
        #expect(session.authEntry == .logIn(notice: .unauthorized))
        #expect(try keychain.readToken() == nil)
    }

    @Test func logOutClearsTheTokenAndShowsLogIn() async throws {
        let api = StubAPI(status: 200, json: Fixtures.profileJSON())
        let (session, keychain) = makeSession(api)
        await session.restoreSession()
        session.logout()
        #expect(!session.isLoggedIn)
        #expect(session.authEntry == .logIn(notice: nil))
        #expect(try keychain.readToken() == nil)
    }
}
