import Foundation
import Observation

// Contenu de l'onglet Objectifs (28:696). Chaque carte charge sa partie : un échec n'efface pas les autres.
struct GoalsOverview: Equatable {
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

    let session: SessionStore
    let healthKit: HealthKitService
    private let calorieGoalService: CalorieGoalService
    private let activityGoalService: ActivityGoalService
    private let weighInService: WeighInService
    private let reminderSettingsService: ReminderSettingsService
    private let healthProfileService: HealthProfileService
    private let healthConsentService: HealthConsentService
    private let profileService: ProfileService
    private let foodService: FoodService
    private let notifications: LocalNotificationScheduler

    init(
        session: SessionStore,
        calorieGoalService: CalorieGoalService,
        activityGoalService: ActivityGoalService,
        weighInService: WeighInService,
        reminderSettingsService: ReminderSettingsService,
        healthProfileService: HealthProfileService,
        healthConsentService: HealthConsentService,
        profileService: ProfileService,
        foodService: FoodService,
        healthKit: HealthKitService,
        notifications: LocalNotificationScheduler
    ) {
        self.session = session
        self.calorieGoalService = calorieGoalService
        self.activityGoalService = activityGoalService
        self.weighInService = weighInService
        self.reminderSettingsService = reminderSettingsService
        self.healthProfileService = healthProfileService
        self.healthConsentService = healthConsentService
        self.profileService = profileService
        self.foodService = foodService
        self.healthKit = healthKit
        self.notifications = notifications
    }

    var profile: UserProfile? { session.user }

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
        if overview == nil { state = .loading }
        let consentActive = self.consentActive
        let timeZone = session.profileTimeZone
        let today = LocalDate(Date(), in: timeZone)
        do {
            async let calorieGoal = calorieGoalService.fetchCalorieGoal()
            async let activityGoals = activityGoalService.fetchActivityGoals()
            async let reminders = reminderSettingsService.fetchReminderSettings()
            // Facultatifs : la page s'affiche sans eux.
            async let progress = try? activityGoalService.fetchProgress()
            async let categories = try? activityGoalService.fetchCategories()
            async let weighIns: [WeighIn]? = consentActive
                ? try? weighInService.fetchWeighIns(from: today.adding(days: -365), to: today)
                : nil
            let overview = GoalsOverview(
                calorieGoal: try await calorieGoal,
                activityGoals: try await activityGoals,
                progress: Dictionary((await progress ?? []).map { ($0.goalID, $0) }, uniquingKeysWith: { first, _ in first }),
                categories: await categories ?? [],
                latestWeighIn: (await weighIns)?.max { $0.weighedOn < $1.weighedOn },
                reminders: try await reminders
            )
            state = .loaded(overview)
            // Les rappels sont reprogrammés à chaque lecture des réglages (RG42). Jamais pendant la visite :
            // programmer retire d'abord les rappels en attente.
            if session.isLoggedIn {
                await notifications.schedule(overview.reminders)
            }
        } catch let error as AppError {
            if !session.handle(error), overview == nil {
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
            session.updateProfile(profile.replacing(calorieGoalDefined: true))
        }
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
        do {
            try await activityGoalService.deleteActivityGoal(id: goal.id)
            await load()
        } catch let error as AppError {
            if !session.handle(error) { actionError = error }
        } catch {}
    }

    func logOut() {
        session.logout()
    }

    // MARK: Écrans ouverts depuis la page

    func makeQuestionnaire(mode: QuestionnaireMode, onFinish: @escaping @MainActor (CalorieGoal?) -> Void) -> QuestionnaireViewModel {
        QuestionnaireViewModel(
            mode: mode,
            session: session,
            healthProfileService: healthProfileService,
            calorieGoalService: calorieGoalService,
            foodService: foodService,
            weighInService: weighInService,
            reminderService: reminderSettingsService,
            notifications: notifications,
            healthKit: healthKit,
            consentActive: consentActive,
            currentGoal: overview?.calorieGoal,
            onFinish: onFinish
        )
    }

    func makeActivityGoalEditor(editing goal: ActivityGoal? = nil) -> ActivityGoalEditorViewModel {
        ActivityGoalEditorViewModel(
            goal: goal,
            categories: overview?.categories ?? [],
            service: activityGoalService,
            session: session
        )
    }

    // Les écrans poussés ne préviennent pas cette page : son .task la relit au retour (pesée, rappels, accord).
    func makeWeight() -> WeightViewModel {
        WeightViewModel(session: session, service: weighInService, healthKit: healthKit)
    }

    func makeReminders() -> RemindersViewModel {
        RemindersViewModel(service: reminderSettingsService, scheduler: notifications, session: session)
    }

    func makeConsent() -> HealthDataViewModel {
        HealthDataViewModel(service: healthConsentService, session: session)
    }

    // « Compte et mot de passe » et « Supprimer mon compte » : le même ViewModel du compte.
    func makeAccount() -> AccountViewModel {
        AccountViewModel(service: profileService, session: session)
    }
}
