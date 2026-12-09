import Foundation
import Observation

// Contenu de l'onglet Objectifs (28:696). Chaque carte charge sa partie : un échec n'efface pas les autres.
struct GoalsOverview: Equatable, Sendable {
    var calorieGoal: CalorieGoal?
    var activityGoals: [ActivityGoal]
    var progress: [UUID: ActivityGoalProgress]
    var categories: [ActivityGoalCategory]
    var latestWeighIn: WeighIn?
    var reminders: [ReminderSetting]
}

@MainActor
@Observable
final class GoalsViewModel {
    private(set) var state: LoadState<GoalsOverview> = .idle
    // Échec d'une action (suppression d'un objectif) : la page reste en place.
    private(set) var actionError: AppError?
    private(set) var deletingGoalID: UUID?

    @ObservationIgnored let environment: AppEnvironment
    @ObservationIgnored private var loadNumber = 0

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    private var session: SessionStore { environment.session }

    var profile: UserProfile? {
        if case .signedIn(let profile) = session.state { return profile }
        return nil
    }

    var consentActive: Bool { profile?.healthConsentActive ?? false }

    var overview: GoalsOverview? { state.loadedValue }

    // Objectifs en cours, dans l'ordre de création.
    var currentActivityGoals: [ActivityGoal] {
        overview?.activityGoals.filter(\.isCurrent) ?? []
    }

    // « 18 h » : l'heure du premier rappel activé, ou nil si tous sont coupés.
    var reminderSummary: ReminderTime? {
        overview?.reminders.first(where: \.isEnabled)?.time
    }

    func categoryName(for goal: ActivityGoal) -> String? {
        guard let id = goal.categoryID else { return nil }
        return overview?.categories.first { $0.id == id }?.name.localized ?? goal.categoryCode
    }

    func load() async {
        loadNumber += 1
        let number = loadNumber
        if overview == nil { state = .loading }
        let generation = session.generation
        let consentActive = self.consentActive
        let timeZone = session.profileTimeZone
        let today = LocalDate(environment.clock.now(), in: timeZone)
        do {
            async let calorieGoal = environment.calorieGoalRepository.fetchCalorieGoal()
            async let activityGoals = environment.activityGoalRepository.fetchActivityGoals()
            async let reminders = environment.reminderSettingsRepository.fetchReminderSettings()
            // Facultatifs : la page s'affiche sans eux.
            async let progress = try? environment.activityGoalRepository.fetchProgress()
            async let categories = try? environment.activityGoalRepository.fetchCategories()
            async let weighIns: [WeighIn]? = consentActive
                ? try? environment.weighInRepository.fetchWeighIns(from: today.adding(days: -365), to: today)
                : nil
            let overview = GoalsOverview(
                calorieGoal: try await calorieGoal,
                activityGoals: try await activityGoals,
                progress: Dictionary((await progress ?? []).map { ($0.goalID, $0) }, uniquingKeysWith: { first, _ in first }),
                categories: await categories ?? [],
                latestWeighIn: (await weighIns)?.max { $0.weighedOn < $1.weighedOn },
                reminders: try await reminders
            )
            guard number == loadNumber, generation == session.generation else { return }
            state = .loaded(overview)
            // Les rappels sont reprogrammés à chaque lecture des réglages (RG42).
            await environment.notificationScheduler.schedule(overview.reminders)
        } catch let error as AppError {
            guard number == loadNumber, generation == session.generation else { return }
            if !session.handle(error, from: generation), overview == nil {
                state = .failed(error)
            }
        } catch {}
    }

    // Objectif calorique enregistré ailleurs (questionnaire, modification) : la carte suit sans recharger.
    func calorieGoalSaved(_ goal: CalorieGoal) {
        guard var overview else { return }
        overview.calorieGoal = goal
        state = .loaded(overview)
        if let profile, !profile.calorieGoalDefined {
            session.updateProfile(profile.replacing(calorieGoalDefined: true), from: session.generation)
        }
    }

    // Retrait du consentement réussi (RG11) : pas de pesée, objectif saisi.
    func consentWithdrawn(_ withdrawal: ConsentWithdrawal) {
        guard var overview else { return }
        overview.latestWeighIn = nil
        if let goal = overview.calorieGoal, let mode = withdrawal.calorieGoalMode {
            overview.calorieGoal = CalorieGoal(
                mode: mode,
                manualKcal: withdrawal.manualKcal ?? goal.manualKcal,
                effectiveKcal: withdrawal.manualKcal ?? goal.effectiveKcal,
                computation: nil,
                proteinG: goal.proteinG,
                carbsG: goal.carbsG,
                fatG: goal.fatG,
                warnings: []
            )
        }
        state = .loaded(overview)
    }

    func clearActionError() {
        actionError = nil
    }

    // Suppression d'un objectif d'activité, après la confirmation de l'écran.
    func delete(_ goal: ActivityGoal) async {
        guard deletingGoalID == nil else { return }
        deletingGoalID = goal.id
        defer { deletingGoalID = nil }
        actionError = nil
        let generation = session.generation
        do {
            try await environment.activityGoalRepository.deleteActivityGoal(id: goal.id)
            guard generation == session.generation else { return }
            await load()
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) { actionError = error }
        } catch {}
    }

    func logOut() {
        session.logOut()
    }

    // MARK: Écrans ouverts depuis la page

    func makeQuestionnaire(mode: QuestionnaireMode, onFinish: @escaping @MainActor (CalorieGoal?) -> Void) -> QuestionnaireViewModel {
        QuestionnaireViewModel(
            mode: mode,
            environment: environment,
            consentActive: consentActive,
            currentGoal: overview?.calorieGoal,
            onFinish: onFinish
        )
    }

    func makeActivityGoalEditor(editing goal: ActivityGoal? = nil) -> ActivityGoalEditorViewModel {
        ActivityGoalEditorViewModel(
            goal: goal,
            categories: overview?.categories ?? [],
            repository: environment.activityGoalRepository,
            session: session
        ) { [weak self] in
            await self?.load()
        }
    }

    func makeWeight() -> WeightViewModel {
        WeightViewModel(environment: environment) { [weak self] in
            await self?.load()
        }
    }

    func makeReminders() -> RemindersViewModel {
        RemindersViewModel(
            repository: environment.reminderSettingsRepository,
            scheduler: environment.notificationScheduler,
            session: session
        ) { [weak self] settings in
            guard let self, var overview = self.overview else { return }
            overview.reminders = settings
            self.state = .loaded(overview)
        }
    }

    func makeConsent() -> HealthDataViewModel {
        HealthDataViewModel(repository: environment.healthConsentRepository, session: session) { [weak self] withdrawal in
            self?.consentWithdrawn(withdrawal)
        } onConsentChanged: { [weak self] in
            await self?.load()
        }
    }

    func makeAccount() -> AccountFormViewModel {
        AccountFormViewModel(repository: environment.profileRepository, session: session)
    }

    func makeDeleteAccount() -> DeleteAccountViewModel {
        DeleteAccountViewModel(repository: environment.profileRepository, session: session)
    }
}
