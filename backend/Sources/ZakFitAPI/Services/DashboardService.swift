import Fluent
import Foundation
import SQLKit

/// Tableau de bord d'un jour local (UC23, RG26, RG31, RG37, RG38, RG40, RG41, RG52). Rien n'est stocké :
/// tout est calculé à la demande. La cible du jour est celle de sa version (GoalService.target).
enum DashboardService {
    /// RG41 : heure locale à partir de laquelle une macro trop basse donne une alerte et une recommandation
    static let eveningHour = 18
    /// RG41 : seuils des alertes de macro, en pourcentage de l'objectif
    static let lowPercent: Decimal = 80
    static let highPercent: Decimal = 110
    /// Durée d'une séance suggérée sans historique (05-contrat-api.md §5)
    static let defaultSessionMinutes = 30
    /// Marche rapide, repli de la suggestion sans historique (02-formules.md §8)
    static let briskWalkCode = "17200"

    static func show(user: User, date: LocalDate, now: Date, on db: any Database) async throws -> DashboardResponseDTO {
        let userID = try user.requireID()
        let today = LocalDate(now, in: user.zone)

        let meals = try await MealService.list(MealFilter(from: date, to: date, mealType: nil, minKcal: nil, maxKcal: nil),
                                               user: user, on: db)
        let consumed = meals.totals
        let target = try await GoalService.target(for: user, on: date, on: db).map(DayCalorieTargetDTO.init)
        let activities = try await HistoryService.activities(on: date, user: user, on: db)
        let consent = try await ConsentService.activeConsent(userID: userID, on: db) != nil
        // Poids courant, donnée de santé : seulement avec un consentement actif (RG10)
        let weight = consent ? try await WeighInService.currentWeight(userID: userID, on: db) : nil

        // RG41 : pour un jour passé, l'heure est considérée comme passée
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = user.zone
        let evening = date < today || calendar.component(.hour, from: now) >= eveningHour

        let week = (start: date.isoWeekStart, end: date.isoWeekStart.adding(days: 6))
        let weekTotals = try await totals(userID: userID, from: week.start, to: week.end, categoryID: nil, on: db)

        var goals: [ActivityGoalProgressDTO] = []
        var suggestions: [DashboardRecommendationDTO] = []
        for goal in try await ActivityGoalService.valid(on: date, userID: userID, on: db) {
            let progress = try await progress(goal, date: date, week: week, userID: userID, on: db)
            goals.append(progress)
            if goal.period == .week, !progress.reached,
               let suggestion = try await suggestion(goal, missing: Decimal(goal.targetValue) - progress.achievedValue,
                                                     weightKg: weight, userID: userID, on: db) {
                suggestions.append(suggestion)
            }
        }

        let nutrition = nutrition(consumed: consumed, target: target, evening: evening)
        return DashboardResponseDTO(
            date: date, generatedAt: now, consumed: consumed,
            mealsCount: meals.days.map(\.meals.count).reduce(0, +),
            calorieTarget: target,
            balanceKcal: target.map { consumed.kcal - Decimal($0.kcalTarget) },
            macros: nutrition.macros,
            burned: HistoryService.burned(activities),
            activeEnergyKcal: consent ? try await HistoryService.activeEnergy(on: date, userID: userID, on: db) : nil,
            weekMinutes: weekTotals.minutes,
            activityGoals: goals,
            alerts: nutrition.alerts,
            recommendations: nutrition.recommendations + suggestions)
    }

    // MARK: - Calories et macros (RG41)

    /// Pourcentage à 0,1 près (0,5 vers le haut)
    static func percent(_ value: Decimal, of target: Decimal) -> Decimal {
        (value * 100 / target).rounded(scale: 1)
    }

    static func consumed(_ totals: NutritionTotalsDTO, _ macro: Macro) -> Decimal {
        switch macro {
        case .protein: totals.proteinG
        case .carbs: totals.carbsG
        case .fat: totals.fatG
        }
    }

    /// Progression des macros, alertes et recommandations « il te manque X g ». Les seuils se comparent sur les
    /// valeurs exactes, pas sur le pourcentage arrondi. Au-delà de 110 % : à toute heure ; sous 80 % et sous
    /// l'objectif : seulement à partir de 18 h (hypothèse C12). Une macro dont l'objectif vaut 0 g n'a ni alerte
    /// ni recommandation, et son pourcentage vaut 0.
    static func nutrition(consumed: NutritionTotalsDTO, target: DayCalorieTargetDTO?, evening: Bool)
        -> (macros: [MacroProgressDTO], alerts: [DashboardAlertDTO], recommendations: [DashboardRecommendationDTO]) {
        guard let target else { return ([], [], []) }
        var macros: [MacroProgressDTO] = []
        var alerts: [DashboardAlertDTO] = []
        var recommendations: [DashboardRecommendationDTO] = []

        let kcalTarget = Decimal(target.kcalTarget)
        if consumed.kcal > kcalTarget {
            alerts.append(.init(code: .calorieGoalExceeded, macro: nil, percent: percent(consumed.kcal, of: kcalTarget),
                                excessKcal: consumed.kcal - kcalTarget))
        }
        for macro in Macro.allCases {
            let value = Self.consumed(consumed, macro)
            let goal = Decimal(target.target(macro))
            let share = goal > 0 ? percent(value, of: goal) : 0
            macros.append(.init(macro: macro, consumedG: value, targetG: target.target(macro), percent: share))
            guard goal > 0 else { continue }
            if value * 100 > goal * highPercent {
                alerts.append(.init(code: .macroHigh, macro: macro, percent: share, excessKcal: nil))
            } else if evening, value * 100 < goal * lowPercent {
                alerts.append(.init(code: .macroLow, macro: macro, percent: share, excessKcal: nil))
            }
            if evening, value < goal {
                recommendations.append(.init(code: .macroMissing, macro: macro, missingG: (goal - value).rounded(scale: 2),
                                             activityGoalID: nil, activityTypeID: nil, minutes: nil, kcal: nil))
            }
        }
        return (macros, alerts, recommendations)
    }

    // MARK: - Objectifs d'activité (RG37, RG38)

    private struct Totals {
        let sessions: Int
        let minutes: Int
        let kcal: Decimal
        let best: Decimal?
    }

    /// Séances non ignorées de la plage, d'une catégorie ou de toutes ; les kcal non renseignées ne comptent pas (RG40)
    private static func totals(userID: UUID, from: LocalDate, to: LocalDate, categoryID: UUID?,
                               on db: any Database) async throws -> Totals {
        var condition: SQLQueryString = """
            a.id_user = \(bind: userID) AND a.is_ignored = FALSE AND a.performed_on BETWEEN \(bind: from) AND \(bind: to)
            """
        if let categoryID { condition += " AND t.id_activity_category = \(bind: categoryID)" }
        let row = try await (db as! any SQLDatabase).raw("""
            SELECT COUNT(*) AS sessions, CAST(COALESCE(SUM(a.duration_min), 0) AS SIGNED) AS minutes,
                   COALESCE(SUM(a.kcal), 0) AS kcal, MAX(a.kcal) AS best
            FROM activity a JOIN activity_type t ON t.id_activity_type = a.id_activity_type
            WHERE \(condition)
            """).first()
        return Totals(sessions: try row?.decode(column: "sessions", as: Int.self) ?? 0,
                      minutes: try row?.decode(column: "minutes", as: Int.self) ?? 0,
                      kcal: try row?.decode(column: "kcal", as: Decimal.self) ?? 0,
                      best: try row?.decode(column: "best", as: Decimal?.self))
    }

    /// Période de l'objectif : le jour, toute la semaine ISO du jour (hypothèse H13), ou la meilleure séance du jour
    private static func progress(_ goal: ActivityGoal, date: LocalDate, week: (start: LocalDate, end: LocalDate),
                                 userID: UUID, on db: any Database) async throws -> ActivityGoalProgressDTO {
        let period = goal.period == .week ? week : (start: date, end: date)
        let totals = try await totals(userID: userID, from: period.start, to: period.end,
                                      categoryID: goal.activityCategoryID, on: db)
        let achieved: Decimal = switch (goal.metric, goal.period) {
        case (.sessions, _): Decimal(totals.sessions)
        case (.minutes, _): Decimal(totals.minutes)
        case (.kcal, .session): totals.best ?? 0
        case (.kcal, _): totals.kcal
        }
        let target = Decimal(goal.targetValue)
        return ActivityGoalProgressDTO(
            activityGoalID: try goal.requireID(), metric: goal.metric, period: goal.period,
            activityCategoryID: goal.activityCategoryID, targetValue: goal.targetValue,
            periodStart: period.start, periodEnd: period.end, achievedValue: achieved,
            percent: percent(achieved, of: target), reached: achieved >= target)
    }

    // MARK: - Suggestion d'activité (RG41, décision 6 du 04/12)

    private struct SuggestedActivity {
        let id: UUID
        let met: Decimal
        /// Durée moyenne des séances de ce type, arrondie au plus proche (hypothèse H10)
        let averageMinutes: Int
    }

    /// Activité la plus pratiquée dans la catégorie de l'objectif (toutes si vide), hors séances ignorées et types
    /// archivés, à égalité la plus récente. Sans historique : la marche rapide si elle compte pour l'objectif.
    private static func suggestedActivity(categoryID: UUID?, userID: UUID, on db: any Database) async throws -> SuggestedActivity? {
        let sql = db as! any SQLDatabase
        var condition: SQLQueryString = "a.id_user = \(bind: userID) AND a.is_ignored = FALSE AND t.is_archived = FALSE"
        if let categoryID { condition += " AND t.id_activity_category = \(bind: categoryID)" }
        if let row = try await sql.raw("""
            SELECT a.id_activity_type, t.met, COUNT(*) AS n, MAX(a.performed_at) AS last_at, AVG(a.duration_min) AS average
            FROM activity a JOIN activity_type t ON t.id_activity_type = a.id_activity_type
            WHERE \(condition)
            GROUP BY a.id_activity_type, t.met
            ORDER BY n DESC, last_at DESC, a.id_activity_type
            LIMIT 1
            """).first() {
            let average = try row.decode(column: "average", as: Decimal.self).rounded(scale: 0)
            return SuggestedActivity(id: try row.decode(column: "id_activity_type", as: UUID.self),
                                     met: try row.decode(column: "met", as: Decimal.self),
                                     averageMinutes: NSDecimalNumber(decimal: average).intValue)
        }
        guard let walk = try await sql.raw("""
            SELECT id_activity_type, met, id_activity_category FROM activity_type
            WHERE compendium_code = \(bind: briskWalkCode) AND is_archived = FALSE
            """).first() else { return nil }
        if let categoryID, try walk.decode(column: "id_activity_category", as: UUID.self) != categoryID { return nil }
        return SuggestedActivity(id: try walk.decode(column: "id_activity_type", as: UUID.self),
                                 met: try walk.decode(column: "met", as: Decimal.self),
                                 averageMinutes: defaultSessionMinutes)
    }

    /// Minutes : celles qui manquent ; séances : une séance de durée moyenne ; kcal : minutes de la formule MET,
    /// arrondies à la minute supérieure (02-formules.md §8). Sans poids, minutes seulement, et pas de suggestion
    /// pour un objectif en kcal. Les kcal affichées sont celles des minutes suggérées, à 2 décimales.
    private static func suggestion(_ goal: ActivityGoal, missing: Decimal, weightKg: Decimal?, userID: UUID,
                                   on db: any Database) async throws -> DashboardRecommendationDTO? {
        guard missing > 0,
              let activity = try await suggestedActivity(categoryID: goal.activityCategoryID, userID: userID, on: db) else { return nil }
        let minutes: Int
        switch goal.metric {
        case .minutes:
            minutes = NSDecimalNumber(decimal: missing).intValue
        case .sessions:
            minutes = activity.averageMinutes
        case .kcal:
            guard let weightKg,
                  let needed = EnergyCalculator.suggestionMinutes(missingKcal: missing, met: activity.met, weightKg: weightKg) else { return nil }
            minutes = needed
        }
        let kcal = weightKg.map { EnergyCalculator.netKcal(met: activity.met, weightKg: $0, minutes: Decimal(minutes)).rounded(scale: 2) }
        return DashboardRecommendationDTO(code: .activitySuggestion, macro: nil, missingG: nil, activityGoalID: try goal.requireID(),
                                          activityTypeID: activity.id, minutes: minutes, kcal: kcal)
    }
}
