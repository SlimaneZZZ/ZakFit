import Foundation
import Security
import Testing
@testable import ZakFit

@MainActor
struct SessionStoreTests {
    private static let consentedProfile = UserProfile(
        id: UserProfile.sample.id,
        firstName: "Zak",
        lastName: "LeBoss",
        email: "zak.leboss@example.com",
        role: .user,
        status: .active,
        timeZone: "Europe/Paris",
        healthConsentActive: true,
        calorieGoalDefined: false
    )

    private func makeStore(
        token: String? = nil,
        profileResult: Result<UserProfile, AppError> = .success(.sample),
        state: SessionState = .launching
    ) -> (SessionStore, InMemoryTokenStore, FakeProfileRepository, FakeAuthRepository) {
        let tokenStore = InMemoryTokenStore(token: token)
        let profiles = FakeProfileRepository(result: profileResult)
        let auth = FakeAuthRepository(tokenStore: tokenStore)
        let store = SessionStore(
            tokenStore: tokenStore,
            authRepository: auth,
            profileRepository: profiles,
            initialState: state
        )
        return (store, tokenStore, profiles, auth)
    }

    @Test func restoreWithoutTokenShowsWelcomeWithoutCallingTheAPI() async {
        let (store, _, profiles, _) = makeStore()
        await store.restore()
        #expect(store.state == .signedOut(.welcome))
        #expect(profiles.fetchCallCount == 0)
    }

    @Test func restoreWithValidTokenOfNewAccountAsksForConsent() async {
        let (store, _, profiles, _) = makeStore(token: "jwt")
        await store.restore()
        #expect(store.state == .needsConsent(.sample))
        #expect(profiles.fetchCallCount == 1)
    }

    @Test func restoreWithValidTokenAndConsentOpensTheTabs() async {
        let (store, _, _, _) = makeStore(token: "jwt", profileResult: .success(Self.consentedProfile))
        await store.restore()
        #expect(store.state == .signedIn(Self.consentedProfile))
    }

    @Test func restoreWithExpiredTokenShowsLogInWithSessionExpired() async {
        let (store, _, _, _) = makeStore(token: "jwt", profileResult: .failure(.unauthorized))
        await store.restore()
        #expect(store.state == .signedOut(.logIn(notice: .sessionExpired)))
    }

    // Chaîne réelle (APIClient) : le 401 de /appios/profile efface aussi le jeton du Trousseau.
    @Test func restoreWithExpiredTokenThroughAPIClientClearsTheToken() async throws {
        let api = StubAPI(status: 401, json: Fixtures.errorJSON("Session expirée. Reconnecte-toi."))
        let tokenStore = InMemoryTokenStore(token: "expired-jwt")
        let client = api.client(tokenStore: tokenStore)
        let store = SessionStore(
            tokenStore: tokenStore,
            authRepository: APIAuthRepository(client: client, tokenStore: tokenStore),
            profileRepository: APIProfileRepository(client: client, tokenStore: tokenStore)
        )
        await store.restore()
        #expect(store.state == .signedOut(.logIn(notice: .sessionExpired)))
        #expect(try tokenStore.readToken() == nil)
    }

    @Test func restoreOfBlockedAccountShowsTheReasonOfTheAPI() async {
        let reason = "Ton compte est bloqué jusqu'au 15/12/2026."
        let (store, _, _, _) = makeStore(token: "jwt", profileResult: .failure(.forbidden(reason: reason)))
        await store.restore()
        #expect(store.state == .signedOut(.logIn(notice: .accountRestricted(reason: reason))))
    }

    @Test func restoreWhenAPIIsDownOffersToRetry() async {
        let (store, _, profiles, _) = makeStore(token: "jwt", profileResult: .failure(.network))
        await store.restore()
        #expect(store.state == .launchFailed(.network))

        profiles.setResult(.success(Self.consentedProfile))
        await store.retryRestore()
        #expect(store.state == .signedIn(Self.consentedProfile))
    }

    // Purge du premier lancement en échec : le jeton trouvé n'est pas utilisé.
    @Test func restoreDoesNotTrustTokenWhenPurgeFailed() async {
        let (store, _, profiles, _) = makeStore(token: "old-install-jwt")
        await store.restore(trustStoredToken: false)
        #expect(store.state == .signedOut(.welcome))
        #expect(profiles.fetchCallCount == 0)
    }

    @Test func restoreRunsOnlyOnce() async {
        let (store, _, profiles, _) = makeStore(token: "jwt")
        await store.restore()
        await store.restore()
        #expect(profiles.fetchCallCount == 1)
    }

    @Test func unreadableKeychainShowsWelcome() async {
        let (store, tokenStore, _, _) = makeStore(token: "jwt")
        tokenStore.failNextCalls(with: KeychainError(status: errSecInteractionNotAllowed))
        await store.restore()
        #expect(store.state == .signedOut(.welcome))
    }

    @Test(arguments: [(false, false, true), (true, false, false), (false, true, false)])
    func destinationAfterLogIn(consent: Bool, goal: Bool, expectsConsent: Bool) {
        let profile = UserProfile(
            id: UUID(), firstName: "Zak", lastName: "LeBoss", email: "zak@example.com",
            role: .user, status: .active, timeZone: "Europe/Paris",
            healthConsentActive: consent, calorieGoalDefined: goal
        )
        let (store, _, _, _) = makeStore(state: .signedOut(.welcome))
        store.didLogIn(profile)
        #expect(store.state == (expectsConsent ? .needsConsent(profile) : .signedIn(profile)))
    }

    @Test func finishingConsentOpensTheTabs() {
        let (store, _, _, _) = makeStore(state: .needsConsent(.sample))
        store.finishConsent(granted: true, from: store.generation)
        guard case .signedIn(let profile) = store.state else {
            Issue.record("État attendu : signedIn, obtenu \(store.state)")
            return
        }
        #expect(profile.healthConsentActive)
    }

    @Test func skippingConsentOpensTheTabsWithoutConsent() {
        let (store, _, _, _) = makeStore(state: .needsConsent(.sample))
        store.finishConsent(granted: false, from: store.generation)
        #expect(store.state == .signedIn(.sample))
    }

    @Test func logOutClearsTheTokenAndShowsLogIn() throws {
        let (store, tokenStore, _, auth) = makeStore(token: "jwt", state: .signedIn(.sample))
        store.logOut()
        #expect(store.state == .signedOut(.logIn(notice: nil)))
        #expect(try tokenStore.readToken() == nil)
        #expect(auth.logOutCallCount == 1)
        #expect(store.logOutError == nil)
    }

    @Test func logOutKeepsTheSessionWhenTheKeychainFails() {
        let (store, tokenStore, _, _) = makeStore(token: "jwt", state: .signedIn(.sample))
        tokenStore.failNextCalls(with: KeychainError(status: errSecInteractionNotAllowed))
        store.logOut()
        #expect(store.state == .signedIn(.sample))
        #expect(store.logOutError == .secureStorage)
    }

    @Test func unauthorizedAnywhereReturnsToLogInWithSessionExpired() {
        let (store, _, _, _) = makeStore(state: .signedIn(.sample))
        #expect(store.handle(.unauthorized, from: store.generation))
        #expect(store.state == .signedOut(.logIn(notice: .sessionExpired)))
    }

    @Test func forbiddenAnywhereReturnsToLogInWithTheReason() {
        let (store, _, _, _) = makeStore(state: .needsConsent(.sample))
        #expect(store.handle(.forbidden(reason: "Ton compte est suspendu."), from: store.generation))
        #expect(store.state == .signedOut(.logIn(notice: .accountRestricted(reason: "Ton compte est suspendu."))))
    }

    @Test func otherErrorsDoNotEndTheSession() {
        let (store, _, _, _) = makeStore(state: .signedIn(.sample))
        #expect(!store.handle(.network, from: store.generation))
        #expect(!store.handle(.tooManyRequests, from: store.generation))
        // 403 métier (aliment de base) : la session continue.
        #expect(!store.handle(.actionDenied, from: store.generation))
        #expect(store.state == .signedIn(.sample))
    }

    @Test func refreshEndsTheSessionWhenTheAccountWasDeleted() async {
        let (store, _, profiles, _) = makeStore(token: "jwt", state: .signedIn(.sample))
        profiles.setResult(.failure(.unauthorized))
        await store.refresh()
        #expect(store.state == .signedOut(.logIn(notice: .sessionExpired)))
    }

    @Test func refreshKeepsTheSessionWhenTheNetworkIsDown() async {
        let (store, _, profiles, _) = makeStore(token: "jwt", state: .signedIn(.sample))
        profiles.setResult(.failure(.network))
        await store.refresh()
        #expect(store.state == .signedIn(.sample))
    }

    @Test func refreshDoesNothingWithoutSession() async {
        let (store, _, profiles, _) = makeStore(state: .signedOut(.welcome))
        await store.refresh()
        #expect(profiles.fetchCallCount == 0)
    }

    // I2 : sessions qui se suivent pendant une requête. A est la session d'avant, B celle d'après.
    private static let userB = UserProfile(
        id: UUID(uuidString: "0B0B0B0B-0000-4000-8000-00000000000B")!,
        firstName: "Bea", lastName: "Other", email: "bea@example.com",
        role: .user, status: .active, timeZone: "Europe/Paris",
        healthConsentActive: true, calorieGoalDefined: true
    )

    private func makeGatedStore(token: String = "A") -> (SessionStore, InMemoryTokenStore, GatedProfileRepository) {
        let tokenStore = InMemoryTokenStore(token: token)
        let profiles = GatedProfileRepository()
        let store = SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: profiles,
            initialState: .signedIn(.sample)
        )
        return (store, tokenStore, profiles)
    }

    // Déconnexion de A puis connexion de B pendant le refresh() de A.
    private func logOutAndLogInB(_ store: SessionStore, _ tokenStore: InMemoryTokenStore) throws {
        store.logOut()
        try tokenStore.saveToken("B")
        store.didLogIn(Self.userB)
    }

    // Sonde P1 réécrite : le 401 tardif de A ne ferme pas la session de B.
    @Test func late401OfPreviousSessionKeepsTheNewSession() async throws {
        let (store, tokenStore, profiles) = makeGatedStore()
        let refresh = Task { await store.refresh() }
        await letTaskStart()

        try logOutAndLogInB(store, tokenStore)
        profiles.respond(.failure(.unauthorized))
        await refresh.value

        #expect(store.state == .signedIn(Self.userB))
        #expect(try tokenStore.readToken() == "B")
    }

    // Sonde P2 réécrite : le 200 tardif de A ne remplace pas le profil de B.
    @Test func late200OfPreviousSessionKeepsTheNewProfile() async throws {
        let (store, tokenStore, profiles) = makeGatedStore()
        let refresh = Task { await store.refresh() }
        await letTaskStart()

        try logOutAndLogInB(store, tokenStore)
        profiles.respond(.success(.sample))
        await refresh.value

        #expect(store.state == .signedIn(Self.userB))
    }

    // Déconnexion seule pendant refresh() : ni le 200 ni le 401 tardif ne rouvrent ou ne changent l'écran.
    @Test(arguments: [Result<UserProfile, AppError>.success(.sample), .failure(.unauthorized)])
    func logOutDuringRefreshIgnoresTheLateResponse(response: Result<UserProfile, AppError>) async throws {
        let (store, tokenStore, profiles) = makeGatedStore()
        let refresh = Task { await store.refresh() }
        await letTaskStart()

        store.logOut()
        profiles.respond(response)
        await refresh.value

        #expect(store.state == .signedOut(.logIn(notice: nil)))
        #expect(try tokenStore.readToken() == nil)
    }

    // Un refresh() en route pour A n'empêche pas celui de B.
    @Test func refreshOfNewSessionRunsWhileTheOldOneIsPending() async throws {
        let (store, tokenStore, profiles) = makeGatedStore()
        let refreshA = Task { await store.refresh() }
        await letTaskStart()
        try logOutAndLogInB(store, tokenStore)

        let refreshB = Task { await store.refresh() }
        await letTaskStart()
        // Les réponses suivent l'ordre des appels : d'abord A (ignorée), puis B.
        profiles.respond(.success(.sample))
        profiles.respond(.failure(.unauthorized))
        await refreshA.value
        await refreshB.value

        // Le 401 de B ferme la session de B : son refresh() a bien eu lieu.
        #expect(store.state == .signedOut(.logIn(notice: .sessionExpired)))
    }

    // handle() appelé par un ViewModel avec la génération d'une session close : sans effet.
    @Test func handleIgnoresAnErrorOfAClosedSession() throws {
        let (store, tokenStore, _) = makeGatedStore()
        let generationA = store.generation
        try logOutAndLogInB(store, tokenStore)

        #expect(!store.handle(.unauthorized, from: generationA))
        #expect(!store.handle(.forbidden(reason: "Ton compte est suspendu."), from: generationA))
        #expect(store.state == .signedIn(Self.userB))
    }

    // I3 (décision du 07/12) : « Plus tard » et « Continuer sans » restent en mémoire. Au relancement,
    // le profil de l'API a toujours ses deux drapeaux faux : le consentement revient. Rien n'est écrit
    // dans UserDefaults.
    @Test func skippedConsentComesBackAtNextLaunch() async throws {
        let keysBefore = Set(UserDefaults.standard.dictionaryRepresentation().keys)
        let tokenStore = InMemoryTokenStore(token: "jwt")
        let firstLaunch = SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(result: .success(.sample))
        )
        await firstLaunch.restore()
        #expect(firstLaunch.state == .needsConsent(.sample))
        firstLaunch.finishConsent(granted: false, from: firstLaunch.generation)
        #expect(firstLaunch.state == .signedIn(.sample))

        let nextLaunch = SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(result: .success(.sample))
        )
        await nextLaunch.restore()
        #expect(nextLaunch.state == .needsConsent(.sample))
        #expect(Set(UserDefaults.standard.dictionaryRepresentation().keys) == keysBefore)
    }

    // M1 : purge en échec au premier lancement, puis connexion : la purge est marquée faite,
    // et le lancement suivant garde la nouvelle session (sonde P4 réécrite).
    @Test func logInAfterFailedPurgeMarksThePurgeDone() throws {
        let suiteName = "com.zakfit.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let tokenStore = InMemoryTokenStore(token: "left-by-previous-install")
        tokenStore.failNextCalls(with: KeychainError(status: errSecInteractionNotAllowed))
        #expect(throws: KeychainError.self) {
            try FirstLaunchTokenPurge.run(defaults: defaults, tokenStore: tokenStore)
        }
        tokenStore.failNextCalls(with: nil)

        let store = SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(),
            initialState: .signedOut(.welcome),
            onTokenSaved: { FirstLaunchTokenPurge.markDone(defaults: defaults) }
        )
        try tokenStore.saveToken("fresh-session")
        store.didLogIn(Self.userB)

        try FirstLaunchTokenPurge.run(defaults: defaults, tokenStore: tokenStore)
        #expect(try tokenStore.readToken() == "fresh-session")
    }
}
