import Foundation

// Dépôts de la visite sans compte : ils lisent les données d'exemple et ne font aucune requête (pas d'APIClient).
// Compilés aussi en Release. Les écritures sont arrêtées avant, par la règle de la visite (WriteAccess) ;
// si l'une passait quand même, le dépôt la refuse sans rien garder (AppError.actionDenied), sans fermer la session.

// Horloge et fuseau de la visite : les données d'exemple sont recalculées à chaque lecture, donc suivent le jour.
struct SampleSource: Sendable {
    let clock: any Clock
    let timeZone: TimeZone

    var data: SampleData { SampleData(now: clock.now(), timeZone: timeZone) }
}

// Refus d'une écriture pendant la visite.
enum SampleWrite {
    static func refused() -> AppError { .actionDenied }
}

// MARK: - Jeton et compte

// La visite n'a jamais de jeton : rien n'est lu ni gardé, le Trousseau n'est pas touché.
struct SampleTokenStore: TokenStore {
    func readToken() throws -> String? { nil }
    func saveToken(_ token: String) throws {}
    func deleteToken() throws {}
}

struct SampleAuthRepository: AuthRepository {
    func register(firstName: String, lastName: String, email: String, password: String, passwordConfirmation: String) async throws -> UserProfile {
        throw SampleWrite.refused()
    }

    func logIn(email: String, password: String) async throws -> UserProfile {
        throw SampleWrite.refused()
    }

    func logOut() throws {}
}

struct SampleProfileRepository: ProfileRepository {
    let source: SampleSource

    func fetchProfile() async throws -> UserProfile {
        SampleData.profile(timeZone: source.timeZone)
    }

    func updateProfile(firstName: String?, lastName: String?, email: String?) async throws -> UserProfile {
        throw SampleWrite.refused()
    }

    func changePassword(current: String, new: String, confirmation: String) async throws {
        throw SampleWrite.refused()
    }

    func updateTimeZone(_ identifier: String) async throws -> UserProfile {
        throw SampleWrite.refused()
    }

    func deleteAccount(password: String) async throws {
        throw SampleWrite.refused()
    }
}

struct SampleHealthConsentRepository: HealthConsentRepository {
    func fetchConsents() async throws -> [HealthConsent] { [] }

    func grantConsent(textVersion: String) async throws -> HealthConsent {
        throw SampleWrite.refused()
    }

    func withdrawConsent() async throws -> ConsentWithdrawal {
        throw SampleWrite.refused()
    }
}

struct SampleHealthProfileRepository: HealthProfileRepository {
    let source: SampleSource

    func fetchHealthProfile() async throws -> HealthProfile {
        let data = source.data
        var profile = HealthProfile.empty
        profile.currentWeightKg = SampleData.weightKg
        profile.currentWeightOn = data.weighIns.first?.weighedOn
        return profile
    }

    func updateHealthProfile(_ changes: HealthProfileChanges) async throws -> HealthProfile {
        throw SampleWrite.refused()
    }
}

// MARK: - Aliments, repas et favoris

// L'éditeur de repas n'ouvre pas pendant la visite : le catalogue reste vide.
struct SampleFoodRepository: FoodRepository {
    func searchFoods(_ query: FoodSearchQuery) async throws -> Page<FoodSummary> {
        Page(items: [], page: query.page, per: query.per, total: 0)
    }

    func food(id: UUID) async throws -> FoodDetail {
        throw AppError.notFound
    }

    func allergens() async throws -> [Allergen] { [] }

    func foodGroups() async throws -> [FoodGroup] { [] }

    func createFood(_ draft: CustomFoodDraft) async throws -> FoodDetail {
        throw SampleWrite.refused()
    }

    func deleteFood(id: UUID) async throws -> FoodDeletionOutcome {
        throw SampleWrite.refused()
    }
}

// Repas et jour de l'écran Repas, depuis les mêmes données que le tableau de bord et l'historique.
struct SampleMealRepository: MealRepository, DayRepository {
    let source: SampleSource

    func day(_ date: LocalDate) async throws -> MealDay {
        let data = source.data
        guard date <= data.today else { throw AppError.validation(reason: "Le jour demandé ne peut pas être dans le futur.") }
        return data.mealDay(on: date)
    }

    func meals(on day: LocalDate) async throws -> [Meal] {
        source.data.meals(on: day)
    }

    func meal(id: UUID) async throws -> Meal {
        let data = source.data
        let days = (0..<SampleData.loggedDays).map { data.today.adding(days: -$0) }
        guard let meal = days.lazy.flatMap({ data.meals(on: $0) }).first(where: { $0.id == id }) else {
            throw AppError.notFound
        }
        return meal
    }

    func createMeal(_ draft: MealDraft, origin: MealOrigin) async throws -> Meal {
        throw SampleWrite.refused()
    }

    func updateMeal(id: UUID, with draft: MealDraft) async throws -> Meal {
        throw SampleWrite.refused()
    }

    func deleteMeal(id: UUID) async throws {
        throw SampleWrite.refused()
    }
}

struct SampleFavoriteMealRepository: FavoriteMealRepository {
    func favorites() async throws -> [FavoriteMeal] { [] }

    func favorite(id: UUID) async throws -> FavoriteMeal {
        throw AppError.notFound
    }

    func createFavorite(name: String, lines: [MealLineInput]) async throws -> FavoriteMeal {
        throw SampleWrite.refused()
    }

    func renameFavorite(id: UUID, to name: String) async throws -> FavoriteMeal {
        throw SampleWrite.refused()
    }

    func deleteFavorite(id: UUID) async throws {
        throw SampleWrite.refused()
    }
}

// MARK: - Séances

// Séances d'exemple, avec les filtres, les tris et les pages de l'API (RG32).
struct SampleActivityRepository: ActivityRepository {
    let source: SampleSource

    func categories() async throws -> [ActivityCategory] {
        SampleCatalog.categories
    }

    func activities(_ query: ActivityQuery) async throws -> Page<Activity> {
        var items = source.data.activities.filter { activity in
            (query.categoryID == nil || activity.categoryID == query.categoryID)
                && (query.from.map { activity.performedOn >= $0 } ?? true)
                && (query.to.map { activity.performedOn <= $0 } ?? true)
                && (query.minDuration.map { activity.durationMin >= $0 } ?? true)
        }
        switch query.sort {
        case .dateDesc: items.sort { $0.performedAt > $1.performedAt }
        case .dateAsc: items.sort { $0.performedAt < $1.performedAt }
        case .type: items.sort { $0.typeName.localized.localizedStandardCompare($1.typeName.localized) == .orderedAscending }
        case .duration: items.sort { $0.durationMin > $1.durationMin }
        }
        let start = max(0, (query.page - 1) * query.per)
        let pageItems = start < items.count ? Array(items[start..<min(items.count, start + query.per)]) : []
        return Page(items: pageItems, page: query.page, per: query.per, total: items.count)
    }

    func estimate(typeID: UUID, durationMin: Int) async throws -> ActivityEstimate {
        throw SampleWrite.refused()
    }

    func createActivity(_ draft: ActivityDraft) async throws -> Activity {
        throw SampleWrite.refused()
    }

    func updateActivity(id: UUID, _ changes: ActivityChanges) async throws -> Activity {
        throw SampleWrite.refused()
    }

    func linkHealthWorkout(activityID: UUID, healthUUID: UUID) async throws -> Activity {
        throw SampleWrite.refused()
    }

    func deleteActivity(id: UUID) async throws {
        throw SampleWrite.refused()
    }
}

// MARK: - Objectifs, pesées et rappels

struct SampleCalorieGoalRepository: CalorieGoalRepository {
    let source: SampleSource

    func fetchCalorieGoal() async throws -> CalorieGoal? {
        source.data.calorieGoal
    }

    func saveComputedGoal() async throws -> CalorieGoal {
        throw SampleWrite.refused()
    }

    func saveManualGoal(kcal: Int) async throws -> CalorieGoal {
        throw SampleWrite.refused()
    }
}

struct SampleActivityGoalRepository: ActivityGoalRepository {
    let source: SampleSource

    func fetchActivityGoals() async throws -> [ActivityGoal] {
        source.data.activityGoals
    }

    func createActivityGoal(_ draft: ActivityGoalDraft) async throws -> ActivityGoal {
        throw SampleWrite.refused()
    }

    func updateActivityGoal(id: UUID, targetValue: Int) async throws -> ActivityGoal {
        throw SampleWrite.refused()
    }

    func deleteActivityGoal(id: UUID) async throws {
        throw SampleWrite.refused()
    }

    func fetchCategories() async throws -> [ActivityGoalCategory] {
        SampleCatalog.categories.map { ActivityGoalCategory(id: $0.id, code: $0.code, name: $0.name) }
    }

    // Même calcul que la carte d'activité du tableau de bord : les deux écrans montrent les mêmes chiffres.
    func fetchProgress() async throws -> [ActivityGoalProgress] {
        let data = source.data
        return data.activityGoals.map { goal in
            let progress = data.progress(of: goal)
            return ActivityGoalProgress(goalID: goal.id, achieved: progress.achievedValue, percent: progress.percent, reached: progress.reached)
        }
    }
}

struct SampleWeighInRepository: WeighInRepository {
    let source: SampleSource

    func fetchWeighIns(from: LocalDate, to: LocalDate) async throws -> [WeighIn] {
        source.data.weighIns.filter { $0.weighedOn >= from && $0.weighedOn <= to }
    }

    func createWeighIn(day: LocalDate, weightKg: Decimal, healthUUID: UUID?, replaceExisting: Bool) async throws -> WeighIn {
        throw SampleWrite.refused()
    }
}

// Rappels coupés : la visite ne programme aucune notification.
struct SampleReminderSettingsRepository: ReminderSettingsRepository {
    func fetchReminderSettings() async throws -> [ReminderSetting] {
        ReminderKind.allCases.map { ReminderSetting(kind: $0, isEnabled: false, time: .defaultTime) }
    }

    func updateReminderSetting(_ setting: ReminderSetting) async throws -> ReminderSetting {
        throw SampleWrite.refused()
    }
}

// Ni autorisation ni notification pendant la visite.
struct SampleNotificationScheduler: NotificationScheduler {
    func requestAuthorization() async -> Bool { false }
    func schedule(_ settings: [ReminderSetting]) async {}
    func cancelAll() async {}
}

// MARK: - Tableau de bord et historique

// Tableau de bord calculé sur les données d'exemple, avec les règles de l'API (DashboardService) : macros à 0,1 près,
// dépassement de la cible, macro au-delà de 110 %, et le soir (dès 18 h) macro sous 80 % et grammes manquants ;
// suggestion de marche pour un objectif hebdomadaire pas encore atteint.
struct SampleDashboardRepository: DashboardRepository {
    let source: SampleSource

    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        let data = source.data
        let day = date ?? data.today
        guard day <= data.today else { throw AppError.validation(reason: "Le jour demandé ne peut pas être dans le futur.") }
        let mealDay = data.mealDay(on: day)
        let consumed = mealDay.consumed
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = data.timeZone
        let isEvening = day < data.today || calendar.component(.hour, from: data.now) >= 18

        var macros: [DashboardMacro] = []
        var alerts: [DashboardAlert] = []
        var recommendations: [DashboardRecommendation] = []
        if let target = mealDay.calorieTarget {
            if consumed.kcal > Decimal(target.kcal) {
                let percent = (consumed.kcal * 100 / Decimal(target.kcal)).rounded(scale: 1)
                alerts.append(.calorieGoalExceeded(percent: percent, excessKcal: (consumed.kcal - Decimal(target.kcal)).rounded(scale: 2)))
            }
            let pairs: [(Macro, Decimal, Int)] = [
                (.protein, consumed.proteinG, target.proteinG),
                (.carbs, consumed.carbsG, target.carbsG),
                (.fat, consumed.fatG, target.fatG),
            ]
            for (macro, grams, targetG) in pairs {
                let percent = (grams * 100 / Decimal(targetG)).rounded(scale: 1)
                macros.append(DashboardMacro(macro: macro, consumedG: grams, targetG: targetG, percent: percent))
                if grams * 100 > Decimal(targetG) * 110 {
                    alerts.append(.macroHigh(macro, percent: percent))
                } else if isEvening, grams * 100 < Decimal(targetG) * 80 {
                    alerts.append(.macroLow(macro, percent: percent))
                }
                if isEvening, grams < Decimal(targetG) {
                    recommendations.append(.macroMissing(macro, missingG: (Decimal(targetG) - grams).rounded(scale: 2)))
                }
            }
        }

        let monday = day.isoWeekMonday
        let weekSoFar = data.activities.filter { $0.performedOn >= monday && $0.performedOn <= day }
        let ofDay = weekSoFar.filter { $0.performedOn == day }
        let goals = data.activityGoals.map { data.progress(of: $0) }
        for goal in goals where goal.period == .week && !goal.reached && goal.metric != .kcal {
            let walking = SampleCatalog.walking
            let minutes = goal.metric == .minutes ? NSDecimalNumber(decimal: Decimal(goal.targetValue) - goal.achievedValue).intValue : 30
            let kcal = SampleCatalog.netKcal(met: walking.met, weightKg: SampleData.weightKg, minutes: minutes)
            recommendations.append(.activitySuggestion(goalID: goal.id, typeID: walking.id, minutes: minutes, kcal: kcal))
        }

        return Dashboard(
            date: day,
            consumed: consumed,
            mealsCount: mealDay.meals.count,
            calorieTarget: mealDay.calorieTarget,
            balanceKcal: mealDay.calorieTarget.map { consumed.kcal - Decimal($0.kcal) },
            macros: macros,
            burned: DashboardBurned(
                kcal: ofDay.compactMap(\.kcal).reduce(0, +),
                sessions: ofDay.count,
                minutes: ofDay.map(\.durationMin).reduce(0, +),
                incomplete: ofDay.contains { $0.kcalStatus == .unknown }
            ),
            activeEnergyKcal: nil,
            weekMinutes: weekSoFar.map(\.durationMin).reduce(0, +),
            activityGoals: goals,
            alerts: alerts,
            recommendations: recommendations
        )
    }
}

// Historique calculé sur les données d'exemple, avec les règles de l'API : périodes même vides, semaines ISO et mois
// civils coupés à la plage, cible comptée seulement pour un jour qui a un repas (RG52), jour futur refusé.
struct SampleHistoryRepository: HistoryRepository {
    let source: SampleSource

    func summary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) async throws -> HistorySummary {
        guard from <= to else { throw AppError.validation(reason: "La fin de la plage précède son début.") }
        guard from.days(to: to) < HistoryWindow.maxRangeDays else {
            throw AppError.validation(reason: "La plage compte 366 jours au plus.")
        }
        let data = source.data
        var days: [HistoryDay] = []
        var date = from
        while date <= to {
            days.append(record(data, on: date))
            date = date.adding(days: 1)
        }
        var periods: [HistoryPeriod] = []
        var start = from
        while start <= to {
            let natural: LocalDate = switch groupBy {
            case .day: start
            case .week: start.isoWeekMonday.adding(days: 6)
            case .month: start.lastOfMonth
            }
            let end = min(natural, to)
            periods.append(Self.period(days.filter { $0.date >= start && $0.date <= end }, start: start, end: end))
            start = end.adding(days: 1)
        }
        return HistorySummary(from: from, to: to, groupBy: groupBy, periods: periods, totals: Self.period(days, start: nil, end: nil))
    }

    func day(_ date: LocalDate) async throws -> HistoryDay {
        let data = source.data
        guard date <= data.today else { throw AppError.validation(reason: "Le jour demandé ne peut pas être dans le futur.") }
        return record(data, on: date)
    }

    private func record(_ data: SampleData, on date: LocalDate) -> HistoryDay {
        let meals = data.meals(on: date)
        let activities = data.activities.filter { $0.performedOn == date }.sorted { $0.performedAt < $1.performedAt }
        return HistoryDay(
            date: date,
            meals: meals,
            consumed: meals.map(\.totals).total,
            activities: activities,
            burned: BurnedSummary(
                kcal: activities.compactMap(\.kcal).reduce(0, +),
                sessions: activities.count,
                minutes: activities.reduce(0) { $0 + $1.durationMin },
                incomplete: activities.contains { $0.kcalStatus == .unknown }
            ),
            activeEnergyKcal: nil,
            calorieTarget: data.target(on: date),
            weighIn: data.weighIns.first { $0.weighedOn == date }
        )
    }

    private static func period(_ days: [HistoryDay], start: LocalDate?, end: LocalDate?) -> HistoryPeriod {
        let targets = days.compactMap { $0.meals.isEmpty ? nil : $0.calorieTarget?.kcal }
        return HistoryPeriod(
            start: start,
            end: end,
            consumed: days.map(\.consumed).total,
            burnedKcal: days.reduce(0) { $0 + $1.burned.kcal },
            burnedIncomplete: days.contains { $0.burned.incomplete },
            sessions: days.reduce(0) { $0 + $1.burned.sessions },
            activityMinutes: days.reduce(0) { $0 + $1.burned.minutes },
            mealsCount: days.reduce(0) { $0 + $1.meals.count },
            daysLogged: days.filter { !$0.meals.isEmpty }.count,
            targetKcal: targets.isEmpty ? nil : targets.reduce(0, +),
            daysWithTarget: targets.count
        )
    }
}
