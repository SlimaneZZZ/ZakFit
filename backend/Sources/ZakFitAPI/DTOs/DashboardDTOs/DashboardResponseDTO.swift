import Foundation
import Vapor

/// Version de l'objectif qui s'applique au jour demandé (schéma DayCalorieTarget, RG52)
struct DayCalorieTargetDTO: Content, Equatable {
    let kcalTarget: Int
    let proteinGTarget: Int
    let carbsGTarget: Int
    let fatGTarget: Int
    let mode: CalorieGoalMode
    let effectiveFrom: LocalDate

    init(_ version: CalorieTargetVersionDTO) {
        kcalTarget = version.kcalTarget
        proteinGTarget = version.proteinGTarget
        carbsGTarget = version.carbsGTarget
        fatGTarget = version.fatGTarget
        mode = version.mode
        effectiveFrom = version.effectiveFrom
    }

    /// Objectif d'une macro, en grammes
    func target(_ macro: Macro) -> Int {
        switch macro {
        case .protein: proteinGTarget
        case .carbs: carbsGTarget
        case .fat: fatGTarget
        }
    }
}

/// Consommé d'une macro face à son objectif (schéma MacroProgress)
struct MacroProgressDTO: Content, Equatable {
    let macro: Macro
    let consumedG: Decimal
    let targetG: Int
    /// Consommé / objectif × 100, à 0,1 près
    let percent: Decimal
}

/// Kcal brûlées d'un jour (schéma BurnedSummary, RG40)
struct BurnedSummaryDTO: Content, Equatable {
    /// Somme des kcal des séances, hors séances non renseignées
    let kcal: Decimal
    let sessions: Int
    let minutes: Int
    /// Au moins une séance non renseignée (RG31)
    let incomplete: Bool
}

/// Progression d'un objectif d'activité sur sa période (schéma ActivityGoalProgress, RG37, RG38)
struct ActivityGoalProgressDTO: Content, Equatable {
    let activityGoalID: UUID
    let metric: GoalMetric
    let period: GoalPeriod
    let activityCategoryID: UUID?
    let targetValue: Int
    let periodStart: LocalDate
    let periodEnd: LocalDate
    /// Pour period = session, la meilleure séance du jour
    let achievedValue: Decimal
    let percent: Decimal
    let reached: Bool

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(activityGoalID, forKey: .activityGoalID)
        try c.encode(metric, forKey: .metric)
        try c.encode(period, forKey: .period)
        try c.encode(activityCategoryID, forKey: .activityCategoryID)
        try c.encode(targetValue, forKey: .targetValue)
        try c.encode(periodStart, forKey: .periodStart)
        try c.encode(periodEnd, forKey: .periodEnd)
        try c.encode(achievedValue, forKey: .achievedValue)
        try c.encode(percent, forKey: .percent)
        try c.encode(reached, forKey: .reached)
    }
}

/// Codes des alertes (RG41, RG49 : l'app compose le texte)
enum DashboardAlertCode: String, Codable, Sendable {
    case calorieGoalExceeded = "calorie_goal_exceeded"
    case macroLow = "macro_low"
    case macroHigh = "macro_high"
}

/// Une alerte du tableau de bord (schéma DashboardAlert)
struct DashboardAlertDTO: Content, Equatable {
    let code: DashboardAlertCode
    let macro: Macro?
    let percent: Decimal?
    /// Dépassement de l'objectif calorique en kcal
    let excessKcal: Decimal?

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(code, forKey: .code)
        try c.encode(macro, forKey: .macro)
        try c.encode(percent, forKey: .percent)
        try c.encode(excessKcal, forKey: .excessKcal)
    }
}

/// Codes des recommandations (RG41, RG49)
enum DashboardRecommendationCode: String, Codable, Sendable {
    case macroMissing = "macro_missing"
    case activitySuggestion = "activity_suggestion"
}

/// Une recommandation du tableau de bord (schéma DashboardRecommendation)
struct DashboardRecommendationDTO: Content, Equatable {
    let code: DashboardRecommendationCode
    let macro: Macro?
    /// « Il te manque X g » (RG41)
    let missingG: Decimal?
    let activityGoalID: UUID?
    /// Activité suggérée : la plus pratiquée dans la catégorie de l'objectif, ou la marche rapide
    let activityTypeID: UUID?
    let minutes: Int?
    /// Vide sans poids connu (RG41)
    let kcal: Decimal?

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(code, forKey: .code)
        try c.encode(macro, forKey: .macro)
        try c.encode(missingG, forKey: .missingG)
        try c.encode(activityGoalID, forKey: .activityGoalID)
        try c.encode(activityTypeID, forKey: .activityTypeID)
        try c.encode(minutes, forKey: .minutes)
        try c.encode(kcal, forKey: .kcal)
    }
}

/// Tout l'écran du tableau de bord d'un jour (schéma DashboardResponse, UC23)
struct DashboardResponseDTO: Content {
    let date: LocalDate
    let generatedAt: Date
    let consumed: NutritionTotalsDTO
    let mealsCount: Int
    let calorieTarget: DayCalorieTargetDTO?
    /// Consommé moins objectif (02-formules.md §8)
    let balanceKcal: Decimal?
    let macros: [MacroProgressDTO]
    let burned: BurnedSummaryDTO
    /// Énergie active de Santé, à part, hors calcul (RG40)
    let activeEnergyKcal: Decimal?
    /// Minutes d'activité de la semaine ISO du jour
    let weekMinutes: Int
    let activityGoals: [ActivityGoalProgressDTO]
    let alerts: [DashboardAlertDTO]
    let recommendations: [DashboardRecommendationDTO]

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(date, forKey: .date)
        try c.encode(generatedAt, forKey: .generatedAt)
        try c.encode(consumed, forKey: .consumed)
        try c.encode(mealsCount, forKey: .mealsCount)
        try c.encode(calorieTarget, forKey: .calorieTarget)
        try c.encode(balanceKcal, forKey: .balanceKcal)
        try c.encode(macros, forKey: .macros)
        try c.encode(burned, forKey: .burned)
        try c.encode(activeEnergyKcal, forKey: .activeEnergyKcal)
        try c.encode(weekMinutes, forKey: .weekMinutes)
        try c.encode(activityGoals, forKey: .activityGoals)
        try c.encode(alerts, forKey: .alerts)
        try c.encode(recommendations, forKey: .recommendations)
    }
}
