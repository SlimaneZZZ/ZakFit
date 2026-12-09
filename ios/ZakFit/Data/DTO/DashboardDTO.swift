import Foundation

// Réponse de GET /appios/dashboard (DashboardResponseDTO de l'API). Toutes les clés sont présentes,
// les valeurs vides valent null. Les codes d'alerte, de conseil, de macro, de métrique ou de période
// inconnus sont écartés sans faire échouer le décodage.
struct DashboardResponse: Decodable, Sendable {
    let date: LocalDate
    let consumed: NutritionTotalsResponse
    let mealsCount: Int
    let calorieTarget: DayCalorieTargetResponse?
    let balanceKcal: Decimal?
    let macros: [DashboardMacroResponse]
    let burned: DashboardBurnedResponse
    let activeEnergyKcal: Decimal?
    let weekMinutes: Int
    let activityGoals: [DashboardActivityGoalResponse]
    let alerts: [DashboardAlertResponse]
    let recommendations: [DashboardRecommendationResponse]

    var dashboard: Dashboard {
        Dashboard(
            date: date,
            consumed: consumed.totals,
            mealsCount: mealsCount,
            calorieTarget: calorieTarget?.target,
            balanceKcal: balanceKcal,
            macros: macros.compactMap(\.macroProgress),
            burned: burned.burned,
            activeEnergyKcal: activeEnergyKcal,
            weekMinutes: weekMinutes,
            activityGoals: activityGoals.compactMap(\.goal),
            alerts: alerts.compactMap(\.alert),
            recommendations: recommendations.compactMap(\.recommendation)
        )
    }
}

struct DashboardMacroResponse: Decodable, Sendable {
    let macro: String
    let consumedG: Decimal
    let targetG: Int
    let percent: Decimal

    var macroProgress: DashboardMacro? {
        guard let macro = Macro(rawValue: macro) else { return nil }
        return DashboardMacro(macro: macro, consumedG: consumedG, targetG: targetG, percent: percent)
    }
}

struct DashboardBurnedResponse: Decodable, Sendable {
    let kcal: Decimal
    let sessions: Int
    let minutes: Int
    let incomplete: Bool

    var burned: DashboardBurned {
        DashboardBurned(kcal: kcal, sessions: sessions, minutes: minutes, incomplete: incomplete)
    }
}

struct DashboardActivityGoalResponse: Decodable, Sendable {
    let activityGoalID: UUID
    let metric: String
    let period: String
    let activityCategoryID: UUID?
    let targetValue: Int
    let periodStart: LocalDate
    let periodEnd: LocalDate
    let achievedValue: Decimal
    let percent: Decimal
    let reached: Bool

    var goal: DashboardActivityGoal? {
        guard let metric = GoalMetric(rawValue: metric), let period = GoalPeriod(rawValue: period) else { return nil }
        return DashboardActivityGoal(
            id: activityGoalID,
            metric: metric,
            period: period,
            categoryID: activityCategoryID,
            targetValue: targetValue,
            periodStart: periodStart,
            periodEnd: periodEnd,
            achievedValue: achievedValue,
            percent: percent,
            reached: reached
        )
    }
}

struct DashboardAlertResponse: Decodable, Sendable {
    let code: String
    let macro: String?
    let percent: Decimal?
    let excessKcal: Decimal?

    // nil pour un code inconnu ou un champ attendu absent.
    var alert: DashboardAlert? {
        let macro = macro.flatMap(Macro.init(rawValue:))
        switch code {
        case "calorie_goal_exceeded":
            guard let percent, let excessKcal else { return nil }
            return .calorieGoalExceeded(percent: percent, excessKcal: excessKcal)
        case "macro_high":
            guard let macro, let percent else { return nil }
            return .macroHigh(macro, percent: percent)
        case "macro_low":
            guard let macro, let percent else { return nil }
            return .macroLow(macro, percent: percent)
        default:
            return nil
        }
    }
}

struct DashboardRecommendationResponse: Decodable, Sendable {
    let code: String
    let macro: String?
    let missingG: Decimal?
    let activityGoalID: UUID?
    let activityTypeID: UUID?
    let minutes: Int?
    let kcal: Decimal?

    // nil pour un code inconnu ou un champ attendu absent.
    var recommendation: DashboardRecommendation? {
        switch code {
        case "macro_missing":
            guard let macro = macro.flatMap(Macro.init(rawValue:)), let missingG else { return nil }
            return .macroMissing(macro, missingG: missingG)
        case "activity_suggestion":
            guard let activityGoalID, let activityTypeID, let minutes else { return nil }
            return .activitySuggestion(goalID: activityGoalID, typeID: activityTypeID, minutes: minutes, kcal: kcal)
        default:
            return nil
        }
    }
}
