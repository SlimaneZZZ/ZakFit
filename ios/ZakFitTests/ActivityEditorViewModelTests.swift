import Foundation
import Testing
@testable import ZakFit

@MainActor
struct ActivityEditorViewModelTests {
    private func makeEditor(
        repository: FakeActivityRepository? = nil,
        health: any HealthService = UnavailableHealthService(),
        session: SessionStore? = nil,
        onSaved: @escaping @MainActor (Activity, ActivitySaveNote?) async -> Void = { _, _ in }
    ) -> (ActivityEditorViewModel, FakeActivityRepository) {
        let repository = repository ?? FakeActivityRepository(clock: ActivityTestSupport.clock, activities: [])
        let editor = ActivityEditorViewModel(
            categories: FakeActivityCatalog.categories,
            repository: repository,
            healthService: health,
            clock: ActivityTestSupport.clock,
            session: session ?? ActivityTestSupport.session(),
            onSaved: onSaved
        )
        return (editor, repository)
    }

    // Oracle : 45 min de « Course modérée » (9,3 MET) à 86,4 kg → (9,3 − 1) × 86,4 × 0,75 = 537,84 ≈ 538 kcal.
    @Test func runningFortyFiveMinutesAtOracleWeightIsEstimatedAt538() async throws {
        let (editor, _) = makeEditor()
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"

        await editor.refreshEstimate()

        guard case .loaded(let estimate) = editor.estimate else {
            Issue.record("Estimation attendue, reçu \(editor.estimate)")
            return
        }
        #expect(estimate.kcal == Decimal(string: "537.84"))
        #expect(NutritionFormat.kcal(try #require(estimate.kcal)) == "538")
        #expect(estimate.weightKg == Decimal(string: "86.4"))
        #expect(estimate.met == Decimal(string: "9.3"))
    }

    // Oracle : 0 et 601 minutes sont refusées ; 1 et 600 sont acceptées (RG30).
    @Test(arguments: [("0", false), ("601", false), ("1", true), ("600", true), ("45", true), ("4,5", false), ("abc", false)])
    func durationMustBeFromOneToSixHundred(text: String, accepted: Bool) {
        let (editor, _) = makeEditor()
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = text

        #expect(editor.isDurationInvalid == !accepted)
        #expect(editor.canSave == accepted)
    }

    @Test func refusedDurationIsNotSent() async {
        let (editor, repository) = makeEditor()
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "601"

        let saved = await editor.save()

        #expect(!saved)
        #expect(repository.createdDrafts.isEmpty)
    }

    // Oracle : une date dans le futur est refusée, avant l'envoi et par l'API (le faux applique RG30).
    @Test func futureDateIsRefused() async throws {
        let (editor, repository) = makeEditor()
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"
        editor.performedAt = ActivityTestSupport.now + 3600

        #expect(editor.isInFuture)
        #expect(!editor.canSave)
        #expect(await editor.save() == false)
        #expect(repository.createdDrafts.isEmpty)

        let draft = ActivityDraft(typeID: FakeActivityCatalog.running.id, performedAt: ActivityTestSupport.now + 60, durationMin: 45)
        await #expect(throws: AppError.validation(reason: nil)) {
            _ = try await repository.createActivity(draft)
        }
    }

    @Test(arguments: [("-1", false), ("5001", false), ("0", true), ("5000", true), ("320,5", true), ("", true)])
    func caloriesMustBeFromZeroToFiveThousand(text: String, accepted: Bool) {
        let (editor, _) = makeEditor()
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"
        editor.kcalText = text

        #expect(editor.isKcalInvalid == !accepted)
        #expect(editor.canSave == accepted)
    }

    // Oracle : sans consentement, l'API répond `no_consent` et la carte devient un message.
    @Test func withoutConsentTheEstimateGivesItsReason() async {
        let repository = FakeActivityRepository(clock: ActivityTestSupport.clock, activities: [], hasConsent: false)
        let (editor, _) = makeEditor(repository: repository, session: ActivityTestSupport.session(healthConsent: false))
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"

        await editor.refreshEstimate()

        guard case .loaded(let estimate) = editor.estimate else {
            Issue.record("Estimation attendue")
            return
        }
        #expect(estimate.unavailableReason == .noConsent)
        #expect(estimate.kcal == nil)
    }

    @Test func withoutWeightTheEstimateGivesItsReason() async {
        let repository = FakeActivityRepository(clock: ActivityTestSupport.clock, activities: [], weightKg: nil)
        let (editor, _) = makeEditor(repository: repository)
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"

        await editor.refreshEstimate()

        #expect(editor.estimate == .loaded(ActivityEstimate(
            kcal: nil, met: Decimal(string: "9.3")!, weightKg: nil, durationMin: 45,
            unavailableReason: .noWeight, outsideFormulaAgeRange: false
        )))
    }

    // Calories saisies : pas d'estimation demandée.
    @Test func enteredCaloriesSkipTheEstimate() async {
        let (editor, repository) = makeEditor()
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"
        editor.kcalText = "400"

        await editor.refreshEstimate()

        #expect(editor.estimate == .none)
        #expect(repository.estimateCallCount == 0)
    }

    @Test func createWithEmptyCaloriesIsEstimatedByTheAPI() async throws {
        var saved: Activity?
        let (editor, repository) = makeEditor { activity, _ in saved = activity }
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"

        #expect(await editor.save())

        let draft = try #require(repository.createdDrafts.first)
        #expect(draft.kcal == nil)
        #expect(draft.durationMin == 45)
        #expect(saved?.kcalStatus == .estimated)
        #expect(saved?.kcal == Decimal(string: "537.84"))
    }

    // Contrat §3 : après le POST, avec l'accord santé, la séance est écrite dans Santé puis son UUID est envoyé.
    @Test func createdActivityIsCopiedToHealthAndLinked() async throws {
        let healthUUID = UUID()
        let health = RecordingHealthService(result: .success(healthUUID))
        var note: ActivitySaveNote? = .healthCopyFailed
        let (editor, repository) = makeEditor(health: health) { _, received in note = received }
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"
        editor.kcalText = "500"

        #expect(await editor.save())

        let workout = try #require(health.workouts.first)
        #expect(workout.compendiumCode == "12050")
        #expect(workout.durationMin == 45)
        #expect(workout.kcal == 500)
        #expect(workout.start == ActivityTestSupport.now)
        let link = try #require(repository.links.first)
        #expect(link.healthUUID == healthUUID)
        #expect(repository.storedActivities.first?.healthUUID == healthUUID)
        #expect(note == nil)
    }

    // Ce soir, UnavailableHealthService renvoie nil : pas de PATCH, pas de note.
    @Test func noHealthUUIDMeansNoLink() async {
        let health = RecordingHealthService(result: .success(nil))
        let (editor, repository) = makeEditor(health: health)
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"

        #expect(await editor.save())

        #expect(health.workouts.count == 1)
        #expect(repository.links.isEmpty)
    }

    @Test func withoutConsentHealthIsNeverCalled() async {
        let health = RecordingHealthService(result: .success(UUID()))
        let (editor, repository) = makeEditor(health: health, session: ActivityTestSupport.session(healthConsent: false))
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"

        #expect(await editor.save())

        #expect(health.workouts.isEmpty)
        #expect(repository.links.isEmpty)
    }

    // Un échec Santé ne fait jamais échouer l'enregistrement : note discrète seulement.
    @Test func healthFailureKeepsTheActivityAndGivesANote() async {
        let health = RecordingHealthService(result: .failure(.init()))
        var note: ActivitySaveNote?
        let (editor, repository) = makeEditor(health: health) { _, received in note = received }
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"

        #expect(await editor.save())

        #expect(repository.storedActivities.count == 1)
        #expect(note == .healthCopyFailed)
        #expect(editor.error == nil)
    }

    // Relecture du lot A, I1 : une séance sans calories modifiée demande l'estimation qu'affiche l'éditeur.
    @Test func editingUnknownKcalActivityRequestsEstimate() async throws {
        let activity = ActivityTestSupport.activity(FakeActivityCatalog.running, hoursAgo: 3, minutes: 40, kcal: nil, status: .unknown)
        let repository = FakeActivityRepository(clock: ActivityTestSupport.clock, activities: [activity])
        let editor = ActivityEditorViewModel(
            activity: activity, categories: FakeActivityCatalog.categories, repository: repository,
            healthService: UnavailableHealthService(), clock: ActivityTestSupport.clock, session: ActivityTestSupport.session()
        )
        // Rien de changé : pas d'envoi, même avec les calories vides.
        #expect(!editor.hasChanges)

        editor.durationText = "50"
        #expect(await editor.save())
        #expect(repository.changes == [ActivityChanges(durationMin: 50, kcal: .reestimate)])
    }

    @Test func editPrefillsAndSendsOnlyChanges() async throws {
        let activity = ActivityTestSupport.activity(FakeActivityCatalog.running, hoursAgo: 3, minutes: 40, kcal: 450, status: .entered)
        let repository = FakeActivityRepository(clock: ActivityTestSupport.clock, activities: [activity])
        let editor = ActivityEditorViewModel(
            activity: activity, categories: FakeActivityCatalog.categories, repository: repository,
            healthService: UnavailableHealthService(), clock: ActivityTestSupport.clock, session: ActivityTestSupport.session()
        )
        #expect(editor.type == FakeActivityCatalog.running)
        #expect(editor.durationText == "40")
        #expect(editor.kcalText == "450")
        #expect(!editor.hasChanges)

        // Calories vidées : nouvelle estimation demandée (kcal: null).
        editor.durationText = "50"
        editor.kcalText = ""
        #expect(editor.hasChanges)
        #expect(await editor.save())

        #expect(repository.changes == [ActivityChanges(durationMin: 50, kcal: .reestimate)])
        let updated = try #require(repository.storedActivities.first)
        #expect(updated.kcalStatus == .estimated)
        #expect(updated.durationMin == 50)
    }

    @Test func editWithoutChangeSendsNothing() async {
        let activity = ActivityTestSupport.activity(FakeActivityCatalog.walking, hoursAgo: 3, minutes: 30, kcal: 120, status: .estimated)
        let repository = FakeActivityRepository(clock: ActivityTestSupport.clock, activities: [activity])
        let editor = ActivityEditorViewModel(
            activity: activity, categories: FakeActivityCatalog.categories, repository: repository,
            healthService: UnavailableHealthService(), clock: ActivityTestSupport.clock, session: ActivityTestSupport.session()
        )
        // Calories estimées : le champ reste vide, l'estimation s'affiche.
        #expect(editor.kcalText == "")

        #expect(await editor.save())
        #expect(repository.changes.isEmpty)
    }

    // Réserve m1 du lot A : le référentiel ne liste plus le type archivé, l'API l'accepte encore pour la séance.
    // La durée se corrige sans changer de type : le PATCH n'envoie pas activityTypeID.
    @Test func activityOfArchivedTypeCanStillBeEdited() async throws {
        let activity = ActivityTestSupport.activity(FakeActivityCatalog.walking, hoursAgo: 3, minutes: 30, kcal: 120, status: .entered)
        let repository = FakeActivityRepository(clock: ActivityTestSupport.clock, activities: [activity])
        let withoutWalking = FakeActivityCatalog.categories.filter { $0.id != FakeActivityCatalog.walkingID }
        let editor = ActivityEditorViewModel(
            activity: activity, categories: withoutWalking, repository: repository,
            healthService: UnavailableHealthService(), clock: ActivityTestSupport.clock, session: ActivityTestSupport.session()
        )
        #expect(editor.type == nil)
        #expect(editor.typeName == FakeActivityCatalog.walking.name)
        #expect(!editor.hasChanges)

        editor.durationText = "40"
        #expect(editor.hasChanges)
        #expect(editor.canSave)
        #expect(await editor.save())

        #expect(repository.changes == [ActivityChanges(durationMin: 40)])
        let updated = try #require(repository.storedActivities.first)
        #expect(updated.durationMin == 40)
        #expect(updated.typeID == FakeActivityCatalog.walking.id)
        #expect(updated.kcal == 120)
    }

    // Une nouvelle séance demande toujours un type.
    @Test func newActivityStillNeedsAType() async {
        let (editor, repository) = makeEditor()
        editor.durationText = "30"
        #expect(!editor.canSave)
        #expect(await editor.save() == false)
        #expect(repository.createdDrafts.isEmpty)
    }

    @Test func archivedTypeConflictIsShown() async {
        let repository = FakeActivityRepository(clock: ActivityTestSupport.clock, activities: [])
        let (editor, _) = makeEditor(repository: repository)
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "45"
        repository.setFailure(.conflict(reason: .archivedActivityType))

        #expect(await editor.save() == false)
        #expect(editor.error == .conflict(reason: .archivedActivityType))
    }
}
