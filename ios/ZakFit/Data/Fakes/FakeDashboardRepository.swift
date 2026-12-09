import Foundation
import Synchronization

#if DEBUG
// Faux tableau de bord, calculé à partir des faux dépôts de la session : un repas ou une séance
// saisis dans la fausse session apparaissent au retour sur l'onglet Aujourd'hui (US21).
// Il reprend les règles de DashboardService : macros à 0,1 près, alertes (dépassement, plus de 110 % à toute heure,
// moins de 80 % le soir dès 18 h), macros manquantes le soir, suggestion d'activité pour un objectif hebdomadaire.
final class FakeDashboardRepository: DashboardRepository {
    private let days: any DayRepository
    private let activities: any ActivityRepository
    private let activityGoals: any ActivityGoalRepository
    private let clock: any Clock
    private let timeZone: TimeZone
    private let activeEnergyKcal: Decimal?
    private let weightKg: Decimal?
    private let failure: Mutex<AppError?>
    private let requestedDates = Mutex<[LocalDate?]>([])

    init(
        days: any DayRepository,
        activities: any ActivityRepository,
        activityGoals: any ActivityGoalRepository,
        clock: any Clock = SystemClock(),
        timeZone: TimeZone = TimeZone(identifier: "Europe/Paris")!,
        activeEnergyKcal: Decimal? = nil,
        weightKg: Decimal? = Decimal(string: "86.4"),
        failure: AppError? = nil
    ) {
        self.days = days
        self.activities = activities
        self.activityGoals = activityGoals
        self.clock = clock
        self.timeZone = timeZone
        self.activeEnergyKcal = activeEnergyKcal
        self.weightKg = weightKg
        self.failure = Mutex(failure)
    }

    var requests: [LocalDate?] { requestedDates.withLock { $0 } }

    func setFailure(_ failure: AppError?) {
        self.failure.withLock { $0 = failure }
    }

    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        requestedDates.withLock { $0.append(date) }
        if let failure = failure.withLock({ $0 }) { throw failure }
        let now = clock.now()
        let today = LocalDate(now, in: timeZone)
        let day = date ?? today
        // Le jour futur est refusé par le faux des repas (400), comme par l'API.
        let mealDay = try await days.day(day)
        let monday = day.isoWeekMonday
        let week = try await activities.activities(ActivityQuery(from: monday, to: monday.adding(days: 6), per: 500)).items
        let goals = try await activityGoals.fetchActivityGoals().filter(\.isCurrent)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let isEvening = day < today || calendar.component(.hour, from: now) >= 18

        let consumed = mealDay.consumed
        let target = mealDay.calorieTarget
        var macros: [DashboardMacro] = []
        var alerts: [DashboardAlert] = []
        var recommendations: [DashboardRecommendation] = []
        if let target {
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
                let percent = targetG == 0 ? 0 : (grams * 100 / Decimal(targetG)).rounded(scale: 1)
                macros.append(DashboardMacro(macro: macro, consumedG: grams, targetG: targetG, percent: percent))
                guard targetG > 0 else { continue }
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

        let ofDay = week.filter { $0.performedOn == day }
        let counted = ofDay.filter { $0.kcalStatus != .unknown }
        let burned = DashboardBurned(
            kcal: counted.compactMap(\.kcal).reduce(0, +),
            sessions: ofDay.count,
            minutes: ofDay.map(\.durationMin).reduce(0, +),
            incomplete: ofDay.contains { $0.kcalStatus == .unknown }
        )
        let weekSoFar = week.filter { $0.performedOn <= day }
        var progress: [DashboardActivityGoal] = []
        for goal in goals {
            let range: ClosedRange<LocalDate> = goal.period == .week ? monday...monday.adding(days: 6) : day...day
            let sessions = weekSoFar.filter { range.contains($0.performedOn) && (goal.categoryID == nil || $0.categoryID == goal.categoryID) }
            let achieved: Decimal = switch (goal.metric, goal.period) {
            case (.minutes, _): Decimal(sessions.map(\.durationMin).reduce(0, +))
            case (.sessions, _): Decimal(sessions.count)
            case (.kcal, .session): sessions.compactMap(\.kcal).max() ?? 0
            case (.kcal, _): sessions.compactMap(\.kcal).reduce(0, +)
            }
            let percent = (achieved * 100 / Decimal(goal.targetValue)).rounded(scale: 1)
            let reached = achieved >= Decimal(goal.targetValue)
            progress.append(DashboardActivityGoal(
                id: goal.id, metric: goal.metric, period: goal.period, categoryID: goal.categoryID,
                targetValue: goal.targetValue, periodStart: range.lowerBound, periodEnd: range.upperBound,
                achievedValue: achieved, percent: percent, reached: reached
            ))
            // Suggestion de marche pour un objectif hebdomadaire en minutes ou en séances, pas encore atteint.
            if goal.period == .week, !reached, goal.metric != .kcal {
                let walking = FakeActivityCatalog.walking
                let minutes = goal.metric == .minutes ? NSDecimalNumber(decimal: Decimal(goal.targetValue) - achieved).intValue : 30
                let kcal = weightKg.map { ((walking.met - 1) * $0 * Decimal(minutes) / 60).rounded(scale: 2) }
                recommendations.append(.activitySuggestion(goalID: goal.id, typeID: walking.id, minutes: minutes, kcal: kcal))
            }
        }

        return Dashboard(
            date: day,
            consumed: consumed,
            mealsCount: mealDay.meals.count,
            calorieTarget: target,
            balanceKcal: target.map { consumed.kcal - Decimal($0.kcal) },
            macros: macros,
            burned: burned,
            activeEnergyKcal: activeEnergyKcal,
            weekMinutes: weekSoFar.map(\.durationMin).reduce(0, +),
            activityGoals: progress,
            alerts: alerts,
            recommendations: recommendations
        )
    }
}

// Réponses fixes, pour les tests de l'écran.
final class StubDashboardRepository: DashboardRepository {
    private let results: Mutex<[Result<Dashboard, AppError>]>
    private let calls = Mutex(0)

    init(_ results: [Result<Dashboard, AppError>]) {
        self.results = Mutex(results)
    }

    var callCount: Int { calls.withLock { $0 } }

    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        calls.withLock { $0 += 1 }
        let result = results.withLock { results in
            results.count > 1 ? results.removeFirst() : results[0]
        }
        return try result.get()
    }
}
#endif
