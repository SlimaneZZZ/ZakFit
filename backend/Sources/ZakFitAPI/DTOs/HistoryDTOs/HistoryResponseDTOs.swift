import Foundation
import Vapor

/// Découpage de l'historique (RG38) : jour, semaine ISO du lundi au dimanche, ou mois civil
enum HistoryGroupBy: String, Codable, Sendable {
    case day, week, month
}

/// Résumé d'une période, ou de toute la plage pour `totals` (schéma HistoryPeriodSummary)
struct HistoryPeriodSummaryDTO: Content, Equatable {
    /// Absents dans `totals`
    let periodStart: LocalDate?
    let periodEnd: LocalDate?
    let consumed: NutritionTotalsDTO
    let burnedKcal: Decimal
    let burnedIncomplete: Bool
    let sessions: Int
    let activityMinutes: Int
    let mealsCount: Int
    /// Jours qui ont au moins un repas
    let daysLogged: Int
    /// Somme des cibles des jours qui ont une cible et au moins un repas (décision du 04/12), null s'il n'y en a pas
    let targetKcal: Int?
    let daysWithTarget: Int

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(periodStart, forKey: .periodStart)
        try c.encodeIfPresent(periodEnd, forKey: .periodEnd)
        try c.encode(consumed, forKey: .consumed)
        try c.encode(burnedKcal, forKey: .burnedKcal)
        try c.encode(burnedIncomplete, forKey: .burnedIncomplete)
        try c.encode(sessions, forKey: .sessions)
        try c.encode(activityMinutes, forKey: .activityMinutes)
        try c.encode(mealsCount, forKey: .mealsCount)
        try c.encode(daysLogged, forKey: .daysLogged)
        try c.encode(targetKcal, forKey: .targetKcal)
        try c.encode(daysWithTarget, forKey: .daysWithTarget)
    }
}

/// Résumés de la plage (schéma HistorySummaryResponse, UC24)
struct HistorySummaryResponseDTO: Content {
    let from: LocalDate
    let to: LocalDate
    let groupBy: HistoryGroupBy
    /// Toutes les périodes de la plage, même vides ; une semaine ou un mois coupé est réduit à la plage
    let periods: [HistoryPeriodSummaryDTO]
    let totals: HistoryPeriodSummaryDTO
}

/// Détail d'un jour (schéma HistoryDayResponse, UC24)
struct HistoryDayResponseDTO: Content {
    let date: LocalDate
    let meals: [MealResponseDTO]
    let consumed: NutritionTotalsDTO
    let activities: [ActivityResponseDTO]
    let burned: BurnedSummaryDTO
    let activeEnergyKcal: Decimal?
    let calorieTarget: DayCalorieTargetDTO?
    /// Seulement avec un consentement actif (RG10)
    let weighIn: WeighInResponseDTO?

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(date, forKey: .date)
        try c.encode(meals, forKey: .meals)
        try c.encode(consumed, forKey: .consumed)
        try c.encode(activities, forKey: .activities)
        try c.encode(burned, forKey: .burned)
        try c.encode(activeEnergyKcal, forKey: .activeEnergyKcal)
        try c.encode(calorieTarget, forKey: .calorieTarget)
        try c.encode(weighIn, forKey: .weighIn)
    }
}
