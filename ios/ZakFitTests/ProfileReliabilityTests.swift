import Foundation
import Synchronization
import Testing
@testable import ZakFit

// Sprint Fiabilité (09/12), lot R2 : réserves de la relecture du lot B (Profil, Objectifs, Réglages).

// MARK: - Faux propres à ces tests

// Rappels : le n-ième PATCH échoue (réseau), les précédents sont enregistrés comme par l'API.
final class FailingReminderSettingsRepository: ReminderSettingsRepository {
    private struct State {
        var settings: [ReminderSetting]
        var updates: [ReminderSetting] = []
    }

    private let state: Mutex<State>
    private let failingUpdate: Mutex<Int?>

    init(failingUpdate: Int?) {
        state = Mutex(State(settings: ReminderKind.allCases.map { ReminderSetting(kind: $0, isEnabled: true, time: .defaultTime) }))
        self.failingUpdate = Mutex(failingUpdate)
    }

    var stored: [ReminderSetting] { state.withLock { $0.settings } }
    var updates: [ReminderSetting] { state.withLock { $0.updates } }

    func stopFailing() {
        failingUpdate.withLock { $0 = nil }
    }

    func fetchReminderSettings() async throws -> [ReminderSetting] {
        state.withLock { $0.settings }
    }

    func updateReminderSetting(_ setting: ReminderSetting) async throws -> ReminderSetting {
        let failing = failingUpdate.withLock { $0 }
        return try state.withLock { state in
            if let failing, state.updates.count + 1 >= failing { throw AppError.network }
            state.updates.append(setting)
            if let index = state.settings.firstIndex(where: { $0.kind == setting.kind }) { state.settings[index] = setting }
            return setting
        }
    }
}

// Rappels : la lecture attend la réponse libérée par le test.
final class GatedReminderSettingsRepository: ReminderSettingsRepository {
    private let gate = Gate<[ReminderSetting]>()

    func respond(_ result: Result<[ReminderSetting], AppError>) {
        gate.respond(result)
    }

    func fetchReminderSettings() async throws -> [ReminderSetting] {
        try await gate.wait()
    }

    func updateReminderSetting(_ setting: ReminderSetting) async throws -> ReminderSetting { setting }
}

// Compte : la modification du profil et le changement de mot de passe attendent la réponse du test.
final class GatedAccountRepository: ProfileRepository {
    private let profileGate = Gate<UserProfile>()
    private let passwordGate = Gate<Bool>()

    func respondProfile(_ result: Result<UserProfile, AppError>) {
        profileGate.respond(result)
    }

    func respondPassword(_ result: Result<Bool, AppError>) {
        passwordGate.respond(result)
    }

    func fetchProfile() async throws -> UserProfile { .sample }
    func updateProfile(firstName: String?, lastName: String?, email: String?) async throws -> UserProfile {
        try await profileGate.wait()
    }
    func changePassword(current: String, new: String, confirmation: String) async throws {
        _ = try await passwordGate.wait()
    }
    func updateTimeZone(_ identifier: String) async throws -> UserProfile { throw AppError.server }
    func deleteAccount(password: String) async throws { throw AppError.server }
}

// Pesées : la création attend la réponse du test.
final class GatedWeighInRepository: WeighInRepository {
    private let gate = Gate<WeighIn>()

    func respond(_ result: Result<WeighIn, AppError>) {
        gate.respond(result)
    }

    func fetchWeighIns(from: LocalDate, to: LocalDate) async throws -> [WeighIn] { [] }
    func createWeighIn(day: LocalDate, weightKg: Decimal, healthUUID: UUID?, replaceExisting: Bool) async throws -> WeighIn {
        try await gate.wait()
    }
}

@MainActor
private func makeEnvironment(
    profile: UserProfile = .sample.replacing(healthConsentActive: false, calorieGoalDefined: true),
    profileRepository: (any ProfileRepository)? = nil,
    weighInRepository: (any WeighInRepository)? = nil,
    reminderRepository: any ReminderSettingsRepository = FakeReminderSettingsRepository(),
    scheduler: any NotificationScheduler = FakeNotificationScheduler(),
    sessionState: SessionState? = nil
) -> AppEnvironment {
    let tokenStore = InMemoryTokenStore(token: "jwt")
    let clock = FixedClock(instant: ProfileTestContext.noon)
    let flag = FakeConsentFlag(isActive: profile.healthConsentActive)
    let meals = FakeMealRepository(clock: clock, timeZone: .current)
    return AppEnvironment(
        tokenStore: tokenStore,
        authRepository: FakeAuthRepository(tokenStore: tokenStore),
        profileRepository: profileRepository ?? FakeProfileRepository(result: .success(profile)),
        healthConsentRepository: FakeHealthConsentRepository(clock: clock),
        foodRepository: FakeFoodRepository(),
        mealRepository: meals,
        dayRepository: meals,
        favoriteMealRepository: FakeFavoriteMealRepository(),
        activityRepository: FakeActivityRepository(clock: clock),
        healthProfileRepository: FakeHealthProfileRepository(profile: .empty, consent: flag),
        calorieGoalRepository: FakeCalorieGoalRepository(goal: nil, consent: flag),
        activityGoalRepository: FakeActivityGoalRepository(goals: [], clock: clock),
        weighInRepository: weighInRepository ?? FakeWeighInRepository(weighIns: [], consent: flag),
        reminderSettingsRepository: reminderRepository,
        notificationScheduler: scheduler,
        clock: clock,
        sessionState: sessionState ?? .signedIn(profile)
    )
}

// Un autre compte se connecte pendant qu'une requête est en route : nouvelle génération de session.
@MainActor
private func switchAccount(_ session: SessionStore) {
    session.didLogIn(UserProfile.sample.replacing(email: "autre.compte@example.com", healthConsentActive: false, calorieGoalDefined: true))
}

// MARK: - Réserves F

@MainActor
struct ProfileReliabilityFTests {
    // Profil R1 : retrait déjà fait sur un autre appareil. Le 409 doit laisser l'onglet Objectifs
    // dans l'état du serveur (objectif saisi), pas en « Calculé ».
    @Test func withdrawnElsewhereSwitchesGoalToManual() async throws {
        let context = ProfileTestContext(calorieGoal: .sampleComputed)
        let goals = GoalsViewModel(environment: context.environment)
        await goals.load()
        #expect(goals.overview?.calorieGoal?.mode == .computed)
        let healthData = goals.makeConsent()
        await healthData.load()
        #expect(healthData.activeConsent != nil)

        // Ailleurs : l'accord est retiré, l'API passe l'objectif en saisi.
        _ = try await context.consents.withdrawConsent()
        _ = try await context.calorieGoals.saveManualGoal(kcal: 2440)

        await healthData.withdraw()
        #expect(healthData.error == nil)
        #expect(healthData.activeConsent == nil)
        #expect(context.signedInProfile?.healthConsentActive == false)
        #expect(goals.overview?.calorieGoal?.mode == .manual)
        #expect(goals.overview?.calorieGoal?.effectiveKcal == 2440)
    }

    // Profil R1 : le 409 arrivé après un changement de compte ne touche plus à rien.
    @Test func withdrawConflictFromOldSessionIsIgnored() async {
        let context = ProfileTestContext(calorieGoal: .sampleComputed)
        let gated = GatedWithdrawRepository()
        var reloads = 0
        let healthData = HealthDataViewModel(repository: gated, session: context.session) { _ in } onConsentChanged: { reloads += 1 }
        let task = Task { await healthData.withdraw() }
        await letTaskStart()
        switchAccount(context.session)
        gated.respond(.failure(.conflict(reason: .noActiveHealthConsent)))
        await task.value
        #expect(reloads == 0)
        #expect(healthData.state == .idle)
    }

    // Profil R2 : le 2e PATCH de l'heure échoue. Le 1er est enregistré côté serveur :
    // l'écran, la programmation et l'onglet Objectifs doivent le refléter.
    @Test func partialTimeChangeKeepsWhatTheServerSaved() async throws {
        let context = ProfileTestContext()
        let repository = FailingReminderSettingsRepository(failingUpdate: 2)
        var forwarded: [ReminderSetting]?
        let viewModel = RemindersViewModel(repository: repository, scheduler: context.scheduler, session: context.session) {
            forwarded = $0
        }
        await viewModel.load()
        let first = try #require(viewModel.settings.first?.kind)
        let sevenThirty = ReminderTime(hour: 7, minute: 30)
        await viewModel.setTime(try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 7, minute: 30))))

        #expect(viewModel.error == .network)
        #expect(viewModel.settings == repository.stored)
        #expect(viewModel.settings.first { $0.kind == first }?.time == sevenThirty)
        #expect(viewModel.settings.filter { $0.time == .defaultTime }.count == ReminderKind.allCases.count - 1)
        #expect(context.scheduler.scheduled[first] == sevenThirty)
        #expect(forwarded == repository.stored)

        // Nouvel essai à la même heure : seuls les rappels restés à l'ancienne heure repartent.
        repository.stopFailing()
        await viewModel.setTime(try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 7, minute: 30))))
        #expect(viewModel.error == nil)
        #expect(repository.updates.count == ReminderKind.allCases.count)
        #expect(Set(context.scheduler.scheduled.values) == [sevenThirty])
    }

    // Profil « 1500,5 » : l'objectif saisi est un entier ; un séparateur n'est plus supprimé en silence.
    // Relecture R2, m2 : espaces insécable (U+00A0) et fine (U+202F) du français, espaces autour.
    @Test(arguments: [
        ("1500,5", nil as Int?), ("250,0", nil), ("1500.5", nil), ("1 800", 1800), ("2000", 2000),
        ("1\u{00A0}800", 1800), ("1\u{202F}800", 1800), (" 1800 ", 1800)
    ])
    func manualGoalIsReadStrictly(text: String, expected: Int?) async throws {
        let context = ProfileTestContext(consentActive: false)
        var finished = false
        let viewModel = QuestionnaireViewModel(mode: .editGoal, environment: context.environment, consentActive: false) { _ in finished = true }
        await viewModel.load()
        viewModel.manualKcalText = text
        await viewModel.submit()
        let saved = try await context.calorieGoals.fetchCalorieGoal()
        #expect(saved?.manualKcal == expected)
        #expect(finished == (expected != nil))
        if expected == nil {
            #expect(viewModel.fieldErrors[.manualKcal]?.key == "Nombre entier attendu.")
        }
    }
}

// Retrait : la réponse attend le test.
final class GatedWithdrawRepository: HealthConsentRepository {
    private let gate = Gate<ConsentWithdrawal>()

    func respond(_ result: Result<ConsentWithdrawal, AppError>) {
        gate.respond(result)
    }

    func fetchConsents() async throws -> [HealthConsent] { [] }
    func withdrawConsent() async throws -> ConsentWithdrawal { try await gate.wait() }
    func grantConsent(textVersion: String) async throws -> HealthConsent { throw AppError.server }
}

// MARK: - Réserves C

@MainActor
struct ProfileReliabilityCTests {
    // Profil Q1 : email déjà pris, mais la réponse arrive après un changement de compte.
    @Test func lateEmailTakenIsIgnoredAfterAccountSwitch() async {
        let repository = GatedAccountRepository()
        let environment = makeEnvironment(profileRepository: repository)
        let viewModel = AccountFormViewModel(repository: repository, session: environment.session)
        viewModel.firstName = "Zakaria"
        let task = Task { await viewModel.saveProfile() }
        await letTaskStart()
        switchAccount(environment.session)
        repository.respondProfile(.failure(.conflict(reason: .emailTaken)))
        await task.value
        #expect(viewModel.fieldErrors.isEmpty)
    }

    // Profil Q1 : mot de passe refusé (400), réponse arrivée après un changement de compte.
    @Test func lateValidationIsIgnoredAfterAccountSwitch() async {
        let repository = GatedAccountRepository()
        let environment = makeEnvironment(profileRepository: repository)
        let viewModel = AccountFormViewModel(repository: repository, session: environment.session)
        // Valeur générée : aucun mot de passe écrit en dur.
        let generated = "a1" + UUID().uuidString
        viewModel.currentPassword = generated
        viewModel.newPassword = generated + "b"
        viewModel.confirmation = generated + "b"
        let task = Task { await viewModel.changePassword() }
        await letTaskStart()
        switchAccount(environment.session)
        repository.respondPassword(.failure(.validation(reason: nil)))
        await task.value
        #expect(viewModel.fieldErrors.isEmpty)
    }

    // Profil Q1 : pesée du jour déjà prise (409), réponse arrivée après un changement de compte.
    @Test func lateWeighInConflictIsIgnoredAfterAccountSwitch() async {
        let repository = GatedWeighInRepository()
        let environment = makeEnvironment(weighInRepository: repository)
        let viewModel = WeightViewModel(environment: environment)
        viewModel.entryText = "80"
        let task = Task { await viewModel.submitEntry() }
        await letTaskStart()
        switchAccount(environment.session)
        repository.respond(.failure(.conflict(reason: .weighInDayTaken)))
        await task.value
        #expect(!viewModel.needsReplaceConfirmation)
    }

    // Profil Q1 : les rappels lus pour l'ancien compte ne sont pas programmés.
    @Test func lateRemindersAreNotScheduledAfterAccountSwitch() async {
        let reminders = GatedReminderSettingsRepository()
        let scheduler = FakeNotificationScheduler()
        let environment = makeEnvironment(reminderRepository: reminders, scheduler: scheduler)
        let viewModel = QuestionnaireViewModel(mode: .onboarding, environment: environment, consentActive: false) { _ in }
        let task = Task { await viewModel.requestNotifications() }
        await letTaskStart()
        switchAccount(environment.session)
        reminders.respond(.success(ReminderKind.allCases.map { ReminderSetting(kind: $0, isEnabled: true, time: .defaultTime) }))
        await task.value
        #expect(scheduler.scheduled.isEmpty)
    }

    // Profil T1 : un fuseau refusé (400 durable) n'est tenté qu'une fois par session.
    @Test func timeZoneIsTriedOncePerSession() async {
        let context = ProfileTestContext(timeZone: "Europe/Paris")
        context.profiles.setResult(.failure(.validation(reason: nil)))
        let montreal = TimeZone(identifier: "America/Montreal")!
        await TimeZoneSync.run(environment: context.environment, deviceTimeZone: montreal)
        await TimeZoneSync.run(environment: context.environment, deviceTimeZone: montreal)
        #expect(context.profiles.timeZoneUpdates == ["America/Montreal"])

        // Nouvelle session : un nouvel essai.
        context.session.didLogIn(UserProfile.sample.replacing(timeZone: "Europe/Paris", healthConsentActive: true, calorieGoalDefined: true))
        await TimeZoneSync.run(environment: context.environment, deviceTimeZone: montreal)
        #expect(context.profiles.timeZoneUpdates.count == 2)
    }

    // Profil T1 : deux apparitions de MainTabView pendant le même envoi → un seul PATCH.
    @Test func concurrentTimeZoneRunsSendOnce() async {
        let context = ProfileTestContext(timeZone: "Europe/Paris")
        let montreal = TimeZone(identifier: "America/Montreal")!
        async let first: Void = TimeZoneSync.run(environment: context.environment, deviceTimeZone: montreal)
        async let second: Void = TimeZoneSync.run(environment: context.environment, deviceTimeZone: montreal)
        _ = await (first, second)
        #expect(context.profiles.timeZoneUpdates == ["America/Montreal"])
    }

    // Profil R3 : à l'ouverture de la session, les rappels du serveur sont programmés.
    @Test func remindersAreScheduledAtSessionStart() async {
        let reminders = FakeReminderSettingsRepository(settings: [
            ReminderSetting(kind: .motivation, isEnabled: true, time: ReminderTime(hour: 7, minute: 15)),
            ReminderSetting(kind: .eveningEncouragement, isEnabled: false, time: .defaultTime)
        ])
        let scheduler = FakeNotificationScheduler()
        let environment = makeEnvironment(reminderRepository: reminders, scheduler: scheduler)
        await RemindersScheduling.rescheduleAtSessionStart(environment: environment)
        #expect(scheduler.scheduled == [.motivation: ReminderTime(hour: 7, minute: 15)])
        // Sans demander l'autorisation : elle se demande au questionnaire ou dans Rappels.
        #expect(scheduler.authorizationRequests == 0)
    }

    // Profil R3 : rien n'est programmé hors session, ni pour un compte qui n'est plus connecté.
    @Test func sessionStartSchedulingRespectsTheSession() async {
        let scheduler = FakeNotificationScheduler()
        let signedOut = makeEnvironment(scheduler: scheduler, sessionState: .signedOut(.welcome))
        await RemindersScheduling.rescheduleAtSessionStart(environment: signedOut)
        #expect(scheduler.scheduled.isEmpty)

        let reminders = GatedReminderSettingsRepository()
        let environment = makeEnvironment(reminderRepository: reminders, scheduler: scheduler)
        let task = Task { await RemindersScheduling.rescheduleAtSessionStart(environment: environment) }
        await letTaskStart()
        environment.session.logOut()
        reminders.respond(.success(ReminderKind.allCases.map { ReminderSetting(kind: $0, isEnabled: true, time: .defaultTime) }))
        await task.value
        #expect(scheduler.scheduled.isEmpty)
    }

    // Profil 24 h : l'heure des rappels suit la langue (« 6:00 PM » en anglais, « 18:00 » en français).
    @Test func reminderTimeFollowsTheLocale() {
        let normalize: (String) -> String = { $0.replacing("\u{202F}", with: " ").replacing("\u{00A0}", with: " ") }
        #expect(normalize(RemindersViewModel.displayText(.defaultTime, locale: Locale(identifier: "en_US"))) == "6:00 PM")
        #expect(normalize(RemindersViewModel.displayText(ReminderTime(hour: 7, minute: 5), locale: Locale(identifier: "en_US"))) == "7:05 AM")
        #expect(RemindersViewModel.displayText(.defaultTime, locale: Locale(identifier: "fr_FR")) == "18:00")
    }
}

// MARK: - Corrections après relecture (relecture R2 du 09/12 : M1, m1, m2, m3, m5)

// Notifications : l'autorisation et la programmation attendent le test. `cancelAll` vide tout, comme iOS.
private final class GatedNotificationScheduler: NotificationScheduler {
    private let authorizationGate = Gate<Bool>()
    private let scheduleGate = Gate<Bool>()
    private let startedGate = Gate<Bool>()
    private let gatesSchedule: Bool
    private let state = Mutex<[ReminderKind: ReminderTime]>([:])

    init(gatesSchedule: Bool = false) {
        self.gatesSchedule = gatesSchedule
    }

    var scheduled: [ReminderKind: ReminderTime] { state.withLock { $0 } }

    func answerAuthorization(_ granted: Bool) {
        authorizationGate.respond(.success(granted))
    }

    func finishScheduling() {
        scheduleGate.respond(.success(true))
    }

    // Attend que la programmation soit en cours (bloquée sur sa porte).
    func untilScheduling() async {
        _ = try? await startedGate.wait()
    }

    func requestAuthorization() async -> Bool {
        (try? await authorizationGate.wait()) ?? false
    }

    // Comme iOS : les anciens rappels sont retirés, puis les nouveaux ajoutés plus tard.
    func schedule(_ settings: [ReminderSetting]) async {
        startedGate.respond(.success(true))
        if gatesSchedule { _ = try? await scheduleGate.wait() }
        state.withLock { $0 = Dictionary(uniqueKeysWithValues: settings.filter(\.isEnabled).map { ($0.kind, $0.time) }) }
    }

    func cancelAll() async {
        state.withLock { $0 = [:] }
    }
}

@MainActor
struct ProfileReliabilityReviewTests {
    private static func date(hour: Int, minute: Int) throws -> Date {
        try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: hour, minute: minute)))
    }

    // M1 : après l'échec partiel, l'écran dit que des rappels sont restés à l'ancienne heure, et « Réessayer »
    // n'envoie que ceux-là, sans passer par une autre heure.
    @Test func partialTimeChangeIsShownAndRetried() async throws {
        let context = ProfileTestContext()
        let repository = FailingReminderSettingsRepository(failingUpdate: 2)
        let viewModel = RemindersViewModel(repository: repository, scheduler: context.scheduler, session: context.session)
        await viewModel.load()
        let sevenThirty = ReminderTime(hour: 7, minute: 30)
        await viewModel.setTime(try Self.date(hour: 7, minute: 30))
        #expect(viewModel.error == .network)
        #expect(viewModel.hasPendingTimeChange)
        #expect(viewModel.time == sevenThirty)

        repository.stopFailing()
        await viewModel.retryTimeChange()
        #expect(viewModel.error == nil)
        #expect(!viewModel.hasPendingTimeChange)
        #expect(repository.updates.count == ReminderKind.allCases.count)
        #expect(viewModel.settings.allSatisfy { $0.time == sevenThirty })
        #expect(Set(context.scheduler.scheduled.values) == [sevenThirty])
    }

    // M1 : si aucun rappel n'a changé (1er PATCH en échec), rien n'est en attente : l'écran garde l'ancienne heure.
    @Test func failedTimeChangeLeavesNothingPending() async throws {
        let context = ProfileTestContext()
        let repository = FailingReminderSettingsRepository(failingUpdate: 1)
        let viewModel = RemindersViewModel(repository: repository, scheduler: context.scheduler, session: context.session)
        await viewModel.load()
        await viewModel.setTime(try Self.date(hour: 7, minute: 30))
        #expect(viewModel.error == .network)
        #expect(!viewModel.hasPendingTimeChange)
        #expect(viewModel.time == .defaultTime)
    }

    // m1 : le séparateur de milliers de la langue est accepté par groupes de 3 chiffres ; une décimale, jamais.
    @Test(arguments: [
        ("1,800", "en_US", 1800 as Int?), ("12,345", "en_US", 12345), ("1800.5", "en_US", nil), ("1500,5", "en_US", nil),
        ("18,00", "en_US", nil), ("1.800", "en_US", nil), ("+1800", "en_US", nil),
        ("1\u{00A0}800", "en_US", 1800), ("1\u{202F}800", "en_US", 1800), (" 1800 ", "en_US", 1800),
        ("1.800", "de_DE", 1800), ("1,800", "de_DE", nil), ("250,0", "de_DE", nil),
        ("1\u{202F}800", "fr_FR", 1800), ("1 800", "fr_FR", 1800), ("1,800", "fr_FR", nil), ("1.800", "fr_FR", nil),
        ("250,0", "fr_FR", nil), ("1500,5", "fr_FR", nil)
    ])
    func wholeNumberFollowsTheLocaleGroupingSeparator(text: String, locale: String, expected: Int?) {
        #expect(QuestionnaireViewModel.wholeNumber(from: text, locale: Locale(identifier: locale)) == expected)
    }

    // m2 : accord déjà donné ailleurs (409) : le profil local passe avec consentement et Objectifs relit le serveur.
    @Test func consentGrantedElsewhereReloadsGoals() async throws {
        let context = ProfileTestContext(consentActive: true)
        let profile = try #require(context.signedInProfile)
        context.session.updateProfile(profile.replacing(healthConsentActive: false), from: context.session.generation)
        var reloads = 0
        let healthData = HealthDataViewModel(repository: context.consents, session: context.session) { _ in } onConsentChanged: { reloads += 1 }
        await healthData.grant()
        #expect(healthData.error == nil)
        #expect(reloads == 1)
        #expect(context.signedInProfile?.healthConsentActive == true)
        #expect(healthData.activeConsent != nil)
    }

    // m2 : le même 409, reçu après un changement de compte, ne touche plus à rien.
    @Test func consentConflictFromOldSessionIsIgnored() async {
        let context = ProfileTestContext(consentActive: false)
        let gated = GatedHealthConsentRepository()
        var reloads = 0
        let healthData = HealthDataViewModel(repository: gated, session: context.session) { _ in } onConsentChanged: { reloads += 1 }
        let task = Task { await healthData.grant() }
        await letTaskStart()
        switchAccount(context.session)
        gated.respond(.failure(.conflict(reason: .healthConsentAlreadyActive)))
        await task.value
        #expect(reloads == 0)
        #expect(healthData.state == .idle)
    }

    // m2 : la réponse à la demande d'autorisation arrive après un changement de compte : ignorée.
    @Test func lateNotificationAuthorizationIsIgnoredAfterAccountSwitch() async {
        let scheduler = GatedNotificationScheduler()
        let environment = makeEnvironment(scheduler: scheduler)
        let viewModel = QuestionnaireViewModel(mode: .onboarding, environment: environment, consentActive: false) { _ in }
        let task = Task { await viewModel.requestNotifications() }
        await letTaskStart()
        switchAccount(environment.session)
        scheduler.answerAuthorization(true)
        await task.value
        #expect(viewModel.notificationsGranted == nil)
        #expect(scheduler.scheduled.isEmpty)
    }

    // m3 : la ligne « Rappels » d'Objectifs suit le format horaire de la langue.
    @Test func goalsReminderRowFollowsTheLocale() {
        let normalize: (String) -> String = { $0.replacing("\u{202F}", with: " ").replacing("\u{00A0}", with: " ") }
        #expect(normalize(ReminderFormat.short(.defaultTime, locale: Locale(identifier: "en_US"))) == "6:00 PM")
        #expect(normalize(ReminderFormat.short(ReminderTime(hour: 18, minute: 30), locale: Locale(identifier: "en_US"))) == "6:30 PM")
        #expect(ReminderFormat.short(.defaultTime, locale: Locale(identifier: "fr_FR")) == "18:00")
    }

    // m5 : déconnexion pendant la programmation de l'ouverture de session : aucun rappel de l'ancien compte ne reste.
    @Test func logOutDuringSessionStartSchedulingLeavesNoReminder() async {
        let scheduler = GatedNotificationScheduler(gatesSchedule: true)
        let environment = makeEnvironment(scheduler: scheduler)
        let task = Task { await RemindersScheduling.rescheduleAtSessionStart(environment: environment) }
        await scheduler.untilScheduling()
        environment.session.logOut()
        scheduler.finishScheduling()
        await task.value
        #expect(scheduler.scheduled.isEmpty)
    }
}
