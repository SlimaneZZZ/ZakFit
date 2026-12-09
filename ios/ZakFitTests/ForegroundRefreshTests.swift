import Foundation
import Testing
@testable import ZakFit

// Retour depuis l'arrière-plan (RootView) : profil relu, puis import Santé, jamais pendant le questionnaire.
@MainActor
struct ForegroundRefreshTests {
    typealias S = HealthTestSupport

    private func session(refreshedConsent: Bool) -> SessionStore {
        let tokenStore = InMemoryTokenStore(token: "jwt")
        return SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(result: .success(S.profile(consent: refreshedConsent))),
            initialState: .signedIn(S.profile(consent: true))
        )
    }

    // Deux retours au premier plan : deux imports, le second repris un jour avant la fin du premier.
    @Test func eachReturnToForegroundImportsHealth() async {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))
        let session = session(refreshedConsent: true)

        await ForegroundRefresh.run(session: session, healthImport: store, dataRefresh: DataRefreshSignal())
        #expect(store.lastSummary?.workouts.imported == 1)
        let firstReads = reader.readWindows.count
        #expect(firstReads > 0)

        await ForegroundRefresh.run(session: session, healthImport: store, dataRefresh: DataRefreshSignal())
        #expect(reader.readWindows.count == 2 * firstReads)
        #expect(reader.readWindows.last?.lowerBound == S.now - S.day)
        #expect(store.lastSummary?.workouts.skippedDuplicates == 1)
    }

    // Le profil relu dit l'accord retiré ailleurs : rien n'est lu dans Santé.
    @Test func consentWithdrawnElsewhereStopsTheImport() async {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))

        await ForegroundRefresh.run(session: session(refreshedConsent: false), healthImport: store, dataRefresh: DataRefreshSignal())
        #expect(reader.callCount == 0)
        #expect(store.lastSummary == nil)
    }

    // Hors session : ni lecture du profil ni lecture de Santé.
    @Test func signedOutSessionImportsNothing() async {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))
        let tokenStore = InMemoryTokenStore(token: nil)
        let session = SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(),
            initialState: .signedOut(.welcome)
        )

        await ForegroundRefresh.run(session: session, healthImport: store, dataRefresh: DataRefreshSignal())
        #expect(reader.callCount == 0)
    }

    // Questionnaire en cours (accord donné à l'instant, onglets pas encore affichés) : rien n'est lu dans Santé.
    @Test func pendingQuestionnaireImportsNothing() async {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        let session = SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(result: .success(S.profile(consent: true))),
            initialState: .needsConsent(S.profile(consent: false))
        )
        session.finishConsent(granted: true, from: session.generation)
        #expect(session.isQuestionnairePending)

        await ForegroundRefresh.run(session: session, healthImport: store, dataRefresh: DataRefreshSignal())
        #expect(reader.callCount == 0)
        #expect(store.lastSummary == nil)
    }

    // Relecture logique I3 : chaque retour au premier plan fait relire l'API aux onglets.
    @Test func returnToForegroundSignalsTheTabs() async {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))
        let signal = DataRefreshSignal()

        await ForegroundRefresh.run(session: session(refreshedConsent: true), healthImport: store, dataRefresh: signal)
        #expect(signal.version == 1)
        // Sans accord : pas d'import, mais le jour a pu changer, le signal part quand même.
        await ForegroundRefresh.run(session: session(refreshedConsent: false), healthImport: store, dataRefresh: signal)
        #expect(signal.version == 2)
    }

    // Import de l'ouverture de session : le signal ne part que si l'import a réussi.
    @Test func sessionStartImportSignalsOnlyAfterASuccessfulImport() async {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))
        let signal = DataRefreshSignal()

        await store.importAutomatically(session: session(refreshedConsent: true), signal: signal)
        #expect(store.completedImports == 1)
        #expect(signal.version == 1)

        let withoutConsent = SessionStore(
            tokenStore: InMemoryTokenStore(token: "jwt"),
            authRepository: FakeAuthRepository(tokenStore: InMemoryTokenStore(token: "jwt")),
            profileRepository: FakeProfileRepository(),
            initialState: .signedIn(S.profile(consent: false))
        )
        await store.importAutomatically(session: withoutConsent, signal: signal)
        #expect(signal.version == 1)
    }
}
