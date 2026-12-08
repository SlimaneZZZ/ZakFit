import Foundation
import Testing
@testable import ZakFit

// Lot Profil (jalon 3) : questionnaire, objectifs, pesées, rappels, compte, retrait, fuseau.

// Faux de HealthService pour ces tests : renvoie un UUID fixe et compte les écritures.
final class RecordingWeightHealthService: HealthService, @unchecked Sendable {
    let uuid = UUID(uuidString: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE")!
    private let lock = NSLock()
    private var _savedWeights: [Double] = []
    private var _authorizationRequests = 0
    let fails: Bool

    init(fails: Bool = false) {
        self.fails = fails
    }

    var savedWeights: [Double] { lock.withLock { _savedWeights } }
    var authorizationRequests: Int { lock.withLock { _authorizationRequests } }
    var isAvailable: Bool { true }

    func requestAuthorization() async throws {
        lock.withLock { _authorizationRequests += 1 }
    }

    func saveWorkout(compendiumCode: String, start: Date, durationMin: Int, kcal: Double?) async throws -> UUID? { nil }

    func saveWeight(kg: Double, day: LocalDate, timeZone: TimeZone) async throws -> UUID? {
        if fails { throw AppError.server }
        lock.withLock { _savedWeights.append(kg) }
        return uuid
    }
}

@MainActor
struct ProfileTestContext {
    let environment: AppEnvironment
    let profiles: FakeProfileRepository
    let consents: FakeHealthConsentRepository
    let consentFlag: FakeConsentFlag
    let healthProfiles: FakeHealthProfileRepository
    let calorieGoals: FakeCalorieGoalRepository
    let weighIns: FakeWeighInRepository
    let reminders: FakeReminderSettingsRepository
    let scheduler: FakeNotificationScheduler
    let health: RecordingWeightHealthService

    static let noon = Date(timeIntervalSince1970: 1_796_731_200) // 2026-12-08 11:00 UTC

    init(
        consentActive: Bool = true,
        calorieGoal: CalorieGoal? = nil,
        weighIns: [WeighIn] = [],
        health: RecordingWeightHealthService = RecordingWeightHealthService(),
        timeZone: String = "Europe/Paris"
    ) {
        let profile = UserProfile.sample.replacing(timeZone: timeZone, healthConsentActive: consentActive, calorieGoalDefined: calorieGoal != nil)
        let tokenStore = InMemoryTokenStore(token: "jwt")
        let clock = FixedClock(instant: Self.noon)
        let flag = FakeConsentFlag(isActive: consentActive)
        profiles = FakeProfileRepository(result: .success(profile))
        consents = FakeHealthConsentRepository(
            consents: consentActive ? [HealthConsent(id: UUID(), textVersion: "2026-11-v1", grantedAt: Self.noon, withdrawnAt: nil)] : [],
            clock: clock,
            onWithdraw: { flag.isActive = false }
        )
        consentFlag = flag
        healthProfiles = FakeHealthProfileRepository(profile: .empty, consent: flag)
        calorieGoals = FakeCalorieGoalRepository(goal: calorieGoal, consent: flag)
        self.weighIns = FakeWeighInRepository(weighIns: weighIns, consent: flag)
        reminders = FakeReminderSettingsRepository()
        scheduler = FakeNotificationScheduler()
        self.health = health
        let meals = FakeMealRepository(clock: clock, timeZone: .current)
        environment = AppEnvironment(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: profiles,
            healthConsentRepository: consents,
            foodRepository: FakeFoodRepository(),
            mealRepository: meals,
            dayRepository: meals,
            favoriteMealRepository: FakeFavoriteMealRepository(),
            activityRepository: FakeActivityRepository(clock: clock),
            healthProfileRepository: healthProfiles,
            calorieGoalRepository: calorieGoals,
            activityGoalRepository: FakeActivityGoalRepository(goals: [], clock: clock),
            weighInRepository: self.weighIns,
            reminderSettingsRepository: reminders,
            notificationScheduler: scheduler,
            healthService: health,
            clock: clock,
            sessionState: .signedIn(profile)
        )
    }

    var session: SessionStore { environment.session }

    var signedInProfile: UserProfile? {
        if case .signedIn(let profile) = session.state { return profile }
        return nil
    }
}

@MainActor
struct QuestionnaireTests {
    // Oracle : 1994, homme, 180 cm, 86,4 kg, modéré, perte → 2 440 kcal, REE 1 834 (valeurs du faux, calquées sur l'API).
    @Test func fullQuestionnaireSavesProfileFirstWeighInAndComputedGoal() async throws {
        let context = ProfileTestContext()
        var finishedGoal: CalorieGoal?
        let viewModel = QuestionnaireViewModel(mode: .onboarding, environment: context.environment, consentActive: true) { finishedGoal = $0 }
        await viewModel.load()

        viewModel.birthYearText = "1994"
        viewModel.sex = .male
        viewModel.heightText = "180"
        viewModel.weightText = "86,4"
        await viewModel.submit()
        #expect(viewModel.step == .activity)
        // Santé d'abord, puis la pesée avec l'UUID Santé (interface HealthService).
        #expect(context.health.savedWeights == [86.4])
        #expect(context.weighIns.receivedHealthUUIDs == [context.health.uuid])
        #expect(context.weighIns.weighIns.first?.weightKg == Decimal(string: "86.4"))

        viewModel.activityLevel = .moderate
        viewModel.orientation = .lose
        await viewModel.submit()
        #expect(viewModel.step == .diet)

        viewModel.isVegetarian = true
        await viewModel.submit()
        #expect(viewModel.step == .goal)
        let goal = try #require(viewModel.computedGoal.loadedValue)
        #expect(goal.effectiveKcal == 2440)
        #expect(goal.computation?.restingKcal == 1834)

        await viewModel.submit()
        #expect(viewModel.step == .permissions)
        await viewModel.requestHealthAccess()
        #expect(context.health.authorizationRequests == 1)
        await viewModel.requestNotifications()
        #expect(context.scheduler.scheduled.count == 4)
        await viewModel.submit()
        #expect(finishedGoal?.effectiveKcal == 2440)

        let updates = context.healthProfiles.receivedUpdates
        #expect(updates.count == 3)
        #expect(updates[0].birthYear == 1994 && updates[0].heightCm == 180 && updates[0].sex == .male)
        #expect(updates[2].diet?.meatPreference == nil && updates[2].diet?.isVegetarian == true)
    }

    @Test func outOfBoundsValuesAreRefusedBeforeSending() async {
        let context = ProfileTestContext()
        let viewModel = QuestionnaireViewModel(mode: .onboarding, environment: context.environment, consentActive: true) { _ in }
        viewModel.birthYearText = "2015"
        viewModel.sex = .female
        viewModel.heightText = "99"
        viewModel.weightText = "301"
        await viewModel.submit()
        #expect(viewModel.step == .profile)
        #expect(viewModel.fieldErrors.keys.sorted { "\($0)" < "\($1)" }.count == 3)
        #expect(context.healthProfiles.receivedUpdates.isEmpty)
    }

    // Oracle : objectif saisi à 1 199 et à 6 001 refusé ; 1 200 accepté.
    @Test(arguments: [("1199", false), ("6001", false), ("1200", true), ("6000", true)])
    func manualGoalBounds(text: String, accepted: Bool) async {
        let context = ProfileTestContext(consentActive: false)
        var finished = false
        let viewModel = QuestionnaireViewModel(mode: .editGoal, environment: context.environment, consentActive: false) { _ in finished = true }
        await viewModel.load()
        #expect(viewModel.showsManualGoal)
        viewModel.manualKcalText = text
        await viewModel.submit()
        #expect(finished == accepted)
        #expect((viewModel.fieldErrors[.manualKcal] == nil) == accepted)
        let saved = try? await context.calorieGoals.fetchCalorieGoal()
        #expect((saved?.manualKcal != nil) == accepted)
    }

    @Test func computedGoalUnavailableFallsBackToManualEntry() async {
        let context = ProfileTestContext(consentActive: true)
        context.consentFlag.isActive = false
        let viewModel = QuestionnaireViewModel(mode: .editGoal, environment: context.environment, consentActive: true) { _ in }
        await viewModel.load()
        #expect(viewModel.showsManualGoal)
    }

    @Test func consentGrantedOpensTheQuestionnaireAndSkipDoesNot() {
        for granted in [true, false] {
            let tokenStore = InMemoryTokenStore(token: "jwt")
            let session = SessionStore(
                tokenStore: tokenStore,
                authRepository: FakeAuthRepository(tokenStore: tokenStore),
                profileRepository: FakeProfileRepository(),
                initialState: .needsConsent(.sample)
            )
            session.finishConsent(granted: granted, from: session.generation)
            #expect(session.isQuestionnairePending == granted)
            session.finishQuestionnaire(from: session.generation)
            #expect(!session.isQuestionnairePending)
        }
    }
}

@MainActor
struct WeighInTests {
    // Oracle : une pesée du même jour demande confirmation, puis remplace la précédente.
    @Test func sameDayWeighInAsksThenReplaces() async throws {
        let today = LocalDate(ProfileTestContext.noon, in: TimeZone(identifier: "Europe/Paris")!)
        let existing = WeighIn(id: UUID(), weighedOn: today, weightKg: 87, source: .manual, healthUUID: nil)
        let context = ProfileTestContext(weighIns: [existing])
        let viewModel = WeightViewModel(environment: context.environment)
        await viewModel.load()
        #expect(viewModel.todayWeighIn != nil)

        viewModel.prepareEntry()
        viewModel.entryText = "86,4"
        await viewModel.submitEntry()
        #expect(viewModel.needsReplaceConfirmation)
        #expect(context.health.savedWeights.isEmpty)

        await viewModel.confirmReplace()
        #expect(context.weighIns.weighIns.count == 1)
        #expect(context.weighIns.weighIns.first?.weightKg == Decimal(string: "86.4"))
        #expect(context.weighIns.receivedHealthUUIDs == [context.health.uuid])
        #expect(viewModel.savedWeighIn != nil)
    }

    @Test func healthFailureDoesNotBlockTheWeighIn() async {
        let context = ProfileTestContext(health: RecordingWeightHealthService(fails: true))
        let viewModel = WeightViewModel(environment: context.environment)
        await viewModel.load()
        viewModel.entryText = "80"
        await viewModel.submitEntry()
        #expect(viewModel.savedWeighIn != nil)
        #expect(viewModel.healthWriteFailed)
        #expect(context.weighIns.receivedHealthUUIDs == [nil])
    }

    @Test func withoutConsentNothingIsReadNorWritten() async {
        let context = ProfileTestContext(consentActive: false)
        let viewModel = WeightViewModel(environment: context.environment)
        await viewModel.load()
        #expect(viewModel.state == .failed(.conflict(reason: .healthConsentRequired)))
        let outcome = try? await WeighInRecorder(repository: context.weighIns, healthService: context.health)
            .record(kg: 80, day: LocalDate(year: 2026, month: 12, day: 8)!, timeZone: .current, consentActive: false, replaceExisting: false)
        #expect(outcome == nil)
        #expect(context.health.savedWeights.isEmpty)
    }

    // Relecture du lot B, P1 : un 409 du jour puis « Remplacer » n'écrit qu'une fois dans Santé.
    @Test func retryAfterSameDayConflictWritesHealthOnce() async throws {
        let context = ProfileTestContext(consentActive: true)
        let recorder = WeighInRecorder(repository: context.weighIns, healthService: context.health)
        let day = LocalDate(year: 2026, month: 12, day: 8)!
        _ = try await recorder.record(kg: 80, day: day, timeZone: .current, consentActive: true, replaceExisting: true)
        let writesBefore = context.health.savedWeights.count

        await #expect(throws: AppError.conflict(reason: .weighInDayTaken)) {
            _ = try await recorder.record(kg: 81, day: day, timeZone: .current, consentActive: true, replaceExisting: false)
        }
        _ = try await recorder.record(kg: 81, day: day, timeZone: .current, consentActive: true, replaceExisting: true)
        #expect(context.health.savedWeights.count == writesBefore + 1)
    }

    @Test func weightInputBounds() {
        #expect(WeightInput.kilograms(from: "29,9") == nil)
        #expect(WeightInput.kilograms(from: "300,01") == nil)
        #expect(WeightInput.kilograms(from: "86.4") == Decimal(string: "86.4"))
        #expect(WeightFormat.signed(Decimal(string: "-1.6")!).hasPrefix("−1"))
    }
}

@MainActor
struct AccountTests {
    // Oracle : mauvais mot de passe → message, pas de déconnexion (400).
    @Test func wrongPasswordKeepsTheSession() async {
        let context = ProfileTestContext()
        let viewModel = DeleteAccountViewModel(repository: context.profiles, session: context.session)
        viewModel.password = "mauvais"
        await viewModel.delete()
        #expect(viewModel.passwordError != nil)
        #expect(context.signedInProfile != nil)
    }

    // Oracle : suppression réussie → accueil, et l'ancien jeton répond 401.
    @Test func deletionReturnsToWelcomeAndOldTokenIsRefused() async throws {
        let context = ProfileTestContext()
        let viewModel = DeleteAccountViewModel(repository: context.profiles, session: context.session)
        viewModel.password = FakeProfileRepository.password
        await viewModel.delete()
        #expect(context.session.state == .signedOut(.welcome))
        #expect(try context.environment.tokenStore.readToken() == nil)
        await #expect(throws: AppError.unauthorized) { try await context.profiles.fetchProfile() }
    }

    // Oracle : retrait → profil local sans consentement, objectif en « Saisi ».
    @Test func withdrawalSwitchesGoalToManual() async {
        let context = ProfileTestContext(calorieGoal: .sampleComputed)
        let goals = GoalsViewModel(environment: context.environment)
        await goals.load()
        #expect(goals.overview?.calorieGoal?.mode == .computed)

        let healthData = goals.makeConsent()
        await healthData.load()
        #expect(healthData.activeConsent != nil)
        await healthData.withdraw()

        #expect(context.signedInProfile?.healthConsentActive == false)
        #expect(goals.overview?.calorieGoal?.mode == .manual)
        #expect(goals.overview?.calorieGoal?.effectiveKcal == 2440)
        #expect(healthData.activeConsent == nil)
    }

    @Test func accountFormSendsOnlyChangedFields() async {
        let context = ProfileTestContext()
        let viewModel = AccountFormViewModel(repository: context.profiles, session: context.session)
        #expect(!viewModel.canSaveProfile)
        viewModel.firstName = "Zakaria"
        viewModel.email = "pas-un-email"
        await viewModel.saveProfile()
        #expect(viewModel.fieldErrors[.email] != nil)
        viewModel.email = "zak.leboss@example.com"
        await viewModel.saveProfile()
        #expect(context.signedInProfile?.firstName == "Zakaria")
        #expect(viewModel.savedMessage != nil)
    }

    @Test func weakPasswordIsRefusedLocally() async {
        let context = ProfileTestContext()
        let viewModel = AccountFormViewModel(repository: context.profiles, session: context.session)
        viewModel.currentPassword = FakeProfileRepository.password
        viewModel.newPassword = "court"
        viewModel.confirmation = "autre"
        await viewModel.changePassword()
        #expect(viewModel.fieldErrors[.newPassword] != nil)
        #expect(viewModel.fieldErrors[.confirmation] != nil)
        #expect(context.profiles.passwordChanges == 0)
    }

    // Décision Q6 : le fuseau de l'iPhone est envoyé seulement s'il diffère.
    @Test func timeZoneIsSentOnlyWhenItDiffers() async {
        let context = ProfileTestContext(timeZone: "Europe/Paris")
        await TimeZoneSync.run(environment: context.environment, deviceTimeZone: TimeZone(identifier: "Europe/Paris")!)
        #expect(context.profiles.timeZoneUpdates.isEmpty)
        await TimeZoneSync.run(environment: context.environment, deviceTimeZone: TimeZone(identifier: "America/Montreal")!)
        #expect(context.profiles.timeZoneUpdates == ["America/Montreal"])
        #expect(context.signedInProfile?.timeZone == "America/Montreal")
    }
}

@MainActor
struct RemindersTests {
    // Oracle : un rappel désactivé n'est plus programmé.
    @Test func disabledReminderIsNoLongerScheduled() async {
        let context = ProfileTestContext()
        let viewModel = RemindersViewModel(repository: context.reminders, scheduler: context.scheduler, session: context.session)
        await viewModel.load()
        #expect(context.scheduler.scheduled.count == 4)
        await viewModel.setEnabled(false, for: .motivation)
        #expect(context.scheduler.scheduled[.motivation] == nil)
        #expect(context.scheduler.scheduled.count == 3)
        let stored = try? await context.reminders.fetchReminderSettings()
        #expect(stored?.first { $0.kind == .motivation }?.isEnabled == false)
    }

    // Relecture du lot B, N1 : activer un rappel demande l'autorisation, et un refus est signalé.
    @Test func enablingReminderRequestsAuthorizationAndReportsDenial() async {
        let context = ProfileTestContext()
        let denying = FakeNotificationScheduler(grantsAuthorization: false)
        let viewModel = RemindersViewModel(repository: context.reminders, scheduler: denying, session: context.session)
        await viewModel.load()
        await viewModel.setEnabled(false, for: .motivation)
        #expect(denying.authorizationRequests == 0)
        await viewModel.setEnabled(true, for: .motivation)
        #expect(denying.authorizationRequests == 1)
        #expect(viewModel.notificationsDenied)
    }

    @Test func timeChangeMovesEveryReminder() async {
        let context = ProfileTestContext()
        let viewModel = RemindersViewModel(repository: context.reminders, scheduler: context.scheduler, session: context.session)
        await viewModel.load()
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 7, minute: 30))!
        await viewModel.setTime(date)
        #expect(Set(context.scheduler.scheduled.values) == [ReminderTime(hour: 7, minute: 30)])
    }

    @Test func reminderTimeParsesBothFormats() {
        #expect(ReminderTime("18:00") == ReminderTime(hour: 18, minute: 0))
        #expect(ReminderTime("07:45:00") == ReminderTime(hour: 7, minute: 45))
        #expect(ReminderTime("24:00") == nil)
        #expect(ReminderTime(hour: 7, minute: 5).apiText == "07:05")
    }
}

struct ProfileRequestTests {
    @Test func weighInBodyCarriesHealthUUIDAndReplaceFlag() throws {
        let body = CreateWeighInRequest(
            weighedOn: LocalDate(year: 2026, month: 12, day: 8)!,
            weightKg: Decimal(string: "86.4")!,
            healthUUID: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee",
            replaceExisting: true
        )
        let json = try #require(try JSONSerialization.jsonObject(with: APIClient.makeEncoder().encode(body)) as? [String: Any])
        #expect(json["weighedOn"] as? String == "2026-12-08")
        #expect(json["healthUUID"] as? String == "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")
        #expect(json["replaceExisting"] as? Bool == true)
        #expect(APIRequest.createWeighIn(body).conflictReason == .healthConsentRequired)
    }

    @Test func vegetarianDietSendsNullMeatPreference() throws {
        let changes = HealthProfileChanges(diet: .init(meatPreference: nil, isVegetarian: true, isVegan: false, allergenIDs: []))
        let data = try APIClient.makeEncoder().encode(UpdateHealthProfileRequest(changes: changes))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["meatPreference"] is NSNull)
        #expect(json["birthYear"] == nil)
        #expect(json["isVegetarian"] as? Bool == true)
    }

    @Test func manualGoalBodyAndReminderPath() throws {
        let data = try APIClient.makeEncoder().encode(SaveCalorieGoalRequest(mode: .computed, manualKcal: nil, macrosCustom: false))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["manualKcal"] == nil)
        #expect(json["mode"] as? String == "computed")
        let request = APIRequest.updateReminderSetting(kind: .eveningEncouragement, UpdateReminderSettingRequest(isEnabled: false, sendTime: "18:00"))
        #expect(request.path == "/appios/reminder-settings/evening_encouragement")
        #expect(APIRequest.deleteAccount(PasswordConfirmationRequest(password: "x")).method == .delete)
    }

    @Test func sessionPeriodOnlyForKcal() {
        #expect(GoalPeriod.available(for: .kcal).contains(.session))
        #expect(!GoalPeriod.available(for: .minutes).contains(.session))
        #expect(!GoalPeriod.available(for: .sessions).contains(.session))
    }

    @Test func goalDecodesFromAPIShape() throws {
        let json = """
        {"id":"3f2b8c1e-7a4d-4e9b-9c21-5d6e8f0a1b2c","mode":"computed","manualKcal":null,"effectiveKcal":2440,
        "computation":{"restingKcal":1834,"pal":1.6,"totalKcal":2934,"orientationAdjustmentKcal":-500,"floorApplied":false,"ceilingApplied":false},
        "proteinGTarget":92,"carbsGTarget":293,"fatGTarget":100,"macrosCustom":false,"warnings":["future_warning"],"updatedAt":"2026-12-08T10:00:00Z"}
        """
        let goal = try APIClient.makeDecoder().decode(CalorieGoalResponse.self, from: Data(json.utf8)).goal
        #expect(goal.effectiveKcal == 2440)
        #expect(goal.computation?.restingKcal == 1834)
        #expect(goal.warnings.isEmpty)
        #expect(goal.percent(ofGrams: 92, kcalPerGram: 4) == 15)
    }
}
