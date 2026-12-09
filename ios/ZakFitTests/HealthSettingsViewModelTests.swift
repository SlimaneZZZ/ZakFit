import Foundation
import Testing
@testable import ZakFit

@MainActor
struct HealthSettingsViewModelTests {
    typealias S = HealthTestSupport

    private func viewModel(reader: FakeHealthService, consent: Bool, apiConsent: Bool? = nil) -> HealthSettingsViewModel {
        let store = HealthImportStore(importer: S.importer(reader: reader, consentActive: apiConsent ?? consent))
        return HealthSettingsViewModel(healthService: reader, importStore: store, session: S.session(consent: consent))
    }

    // Aucun appel HealthKit sans consentement : ni l'état de l'autorisation, ni la lecture.
    @Test func withoutConsentLoadDoesNotTouchHealth() async {
        let reader = FakeHealthService()
        let viewModel = viewModel(reader: reader, consent: false)
        await viewModel.load()

        #expect(viewModel.authorization == nil)
        #expect(!viewModel.canRequestAuthorization)
        #expect(reader.callCount == 0)
    }

    // Oracle : sans consentement, « Importer maintenant » affiche le message du 409, sans appel HealthKit.
    @Test func withoutConsentImportShowsConflict() async {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let viewModel = viewModel(reader: reader, consent: false)
        await viewModel.load()
        #expect(viewModel.canImport)
        await viewModel.importNow()

        #expect(viewModel.importStore.appError == .conflict(reason: .healthConsentRequired))
        #expect(reader.callCount == 0)
    }

    // Profil en retard (accord retiré ailleurs) : l'API tranche, rien n'est lu dans Santé.
    @Test func staleProfileConsentStillReadsNothing() async {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let viewModel = viewModel(reader: reader, consent: true, apiConsent: false)
        await viewModel.importNow()

        #expect(viewModel.importStore.appError == .conflict(reason: .healthConsentRequired))
        #expect(reader.readWindows.isEmpty)
    }

    @Test func authorizationIsRequestedOnce() async {
        let reader = FakeHealthService(authorization: .notRequested)
        let viewModel = viewModel(reader: reader, consent: true)
        await viewModel.load()
        #expect(viewModel.authorization == .notRequested)
        #expect(viewModel.canRequestAuthorization)

        await viewModel.requestAuthorization()
        #expect(viewModel.authorization == .requested(canWriteWorkouts: true, canWriteWeight: true))
        #expect(!viewModel.canRequestAuthorization)
    }

    @Test func importShowsSummary() async {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1), S.workout("golf", daysAgo: 2)])
        let viewModel = viewModel(reader: reader, consent: true)
        await viewModel.load()
        await viewModel.importNow()

        #expect(viewModel.importStore.lastSummary?.workouts.imported == 1)
        #expect(viewModel.importStore.lastSummary?.workouts.skippedUnmapped == 1)
        #expect(viewModel.importStore.appError == nil)
    }

    @Test func unavailableHealthIsShown() async {
        let reader = FakeHealthService(isAvailable: false)
        let viewModel = viewModel(reader: reader, consent: true)
        await viewModel.load()

        #expect(viewModel.authorization == .unavailable)
        #expect(!viewModel.canImport)
        #expect(!viewModel.canRequestAuthorization)
    }

    // Faux Santé : l'écriture rend un UUID seulement si elle est autorisée (contrat de HealthService).
    @Test func fakeWritesOnlyWhenAuthorized() async throws {
        let allowed = FakeHealthService()
        let uuid = try await allowed.saveWorkout(compendiumCode: "12050", start: S.now, durationMin: 45, kcal: 538)
        #expect(uuid != nil)
        #expect(allowed.savedWorkouts.first?.compendiumCode == "12050")

        let refused = FakeHealthService(authorization: .requested(canWriteWorkouts: false, canWriteWeight: false))
        #expect(try await refused.saveWorkout(compendiumCode: "12050", start: S.now, durationMin: 45, kcal: nil) == nil)
        #expect(try await refused.saveWeight(kg: 86.4, day: LocalDate(S.now, in: S.paris), timeZone: S.paris) == nil)
    }
}

// Relecture du lot C (C2) : un lot refusé par le serveur a un texte propre à l'import.
@MainActor
struct HealthImportErrorMessageTests {
    @Test(arguments: [AppError.server, AppError.validation(reason: "body too large")])
    func refusedBatchHasItsOwnText(error: AppError) throws {
        var message = try #require(HealthSettingsView.importErrorMessage(error))
        #expect(message.key == "L'import n'a pas abouti. Rien n'est perdu : réessaie.")
        message.locale = Locale(identifier: "en")
        #expect(String(localized: message) == "The import didn’t go through. Nothing is lost: try again.")
    }

    @Test(arguments: [AppError.network, AppError.conflict(reason: .healthConsentRequired), AppError.tooManyRequests])
    func otherErrorsKeepTheirMessage(error: AppError) {
        #expect(HealthSettingsView.importErrorMessage(error) == nil)
    }
}
