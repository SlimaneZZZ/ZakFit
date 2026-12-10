import Foundation

// Ce que les Services renvoient pendant la visite : chaque écran est calculé sur les données d'exemple,
// avec les règles de l'API, pour que les onglets concordent.
extension SampleData {
    // Recalculées à chaque lecture : les données d'exemple suivent le jour.
    static var current: SampleData {
        SampleData(now: Date(), timeZone: .current)
    }

    static let futureDayReason = "Le jour demandé ne peut pas être dans le futur."

    // MARK: Repas et santé

    func meal(id: UUID) -> Meal? {
        let days = (0..<Self.loggedDays).map { today.adding(days: -$0) }
        return days.lazy.flatMap { meals(on: $0) }.first { $0.id == id }
    }

    var healthProfile: HealthProfile {
        var profile = HealthProfile.empty
        profile.currentWeightKg = Self.weightKg
        profile.currentWeightOn = weighIns.first?.weighedOn
        return profile
    }

    // MARK: Séances

    // Séances d'exemple, avec les filtres, les tris et les pages de l'API (RG32).
    func activityPage(_ query: ActivityQuery) -> Page<Activity> {
        var items = activities.filter { activity in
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

    // Même calcul que la carte d'activité du tableau de bord : les deux écrans montrent les mêmes chiffres.
    var activityGoalProgress: [ActivityGoalProgress] {
        activityGoals.map { goal in
            let progress = progress(of: goal)
            return ActivityGoalProgress(goalID: goal.id, achieved: progress.achievedValue, percent: progress.percent, reached: progress.reached)
        }
    }

    // MARK: Tableau de bord

    // Règles de l'API (DashboardService) : macros à 0,1 près, dépassement de la cible, macro au-delà de 110 %,
    // et le soir (dès 18 h) macro sous 80 % et grammes manquants ; suggestion de marche pour un objectif
    // hebdomadaire pas encore atteint.
    func dashboard(on date: LocalDate?) throws -> Dashboard {
        let day = date ?? today
        guard day <= today else { throw AppError.validation(reason: Self.futureDayReason) }
        let mealDay = mealDay(on: day)
        let consumed = mealDay.consumed
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let isEvening = day < today || calendar.component(.hour, from: now) >= 18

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
        let weekSoFar = activities.filter { $0.performedOn >= monday && $0.performedOn <= day }
        let ofDay = weekSoFar.filter { $0.performedOn == day }
        let goals = activityGoals.map { progress(of: $0) }
        for goal in goals where goal.period == .week && !goal.reached && goal.metric != .kcal {
            let walking = SampleCatalog.walking
            let minutes = goal.metric == .minutes ? NSDecimalNumber(decimal: Decimal(goal.targetValue) - goal.achievedValue).intValue : 30
            let kcal = SampleCatalog.netKcal(met: walking.met, weightKg: Self.weightKg, minutes: minutes)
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

    // MARK: Historique

    // Règles de l'API : périodes même vides, semaines ISO et mois civils coupés à la plage,
    // cible comptée seulement pour un jour qui a un repas (RG52).
    func historySummary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) throws -> HistorySummary {
        guard from <= to else { throw AppError.validation(reason: "La fin de la plage précède son début.") }
        guard from.days(to: to) < HistoryWindow.maxRangeDays else {
            throw AppError.validation(reason: "La plage compte 366 jours au plus.")
        }
        var days: [HistoryDay] = []
        var date = from
        while date <= to {
            days.append(historyRecord(on: date))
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

    func historyDay(_ date: LocalDate) throws -> HistoryDay {
        guard date <= today else { throw AppError.validation(reason: Self.futureDayReason) }
        return historyRecord(on: date)
    }

    private func historyRecord(on date: LocalDate) -> HistoryDay {
        let meals = meals(on: date)
        let activities = activities.filter { $0.performedOn == date }.sorted { $0.performedAt < $1.performedAt }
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
            calorieTarget: target(on: date),
            weighIn: weighIns.first { $0.weighedOn == date }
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
