import Foundation

// Découpage de l'historique (RG38) : jour, semaine ISO du lundi au dimanche, ou mois civil.
enum HistoryGroupBy: String, Codable, Sendable {
    case day
    case week
    case month
}

// Résumé d'une période (schéma HistoryPeriodSummary). `start` et `end` manquent dans `totals`.
struct HistoryPeriod: Equatable, Sendable {
    let start: LocalDate?
    let end: LocalDate?
    // Somme des repas de la période, calculée par l'API (RG26).
    let consumed: NutritionTotals
    // Séances non ignorées, hors séances sans calories (RG31, RG40).
    let burnedKcal: Decimal
    let burnedIncomplete: Bool
    let sessions: Int
    let activityMinutes: Int
    let mealsCount: Int
    // Jours qui ont au moins un repas.
    let daysLogged: Int
    // Somme des cibles des jours qui ont une cible et au moins un repas ; nil s'il n'y en a aucun.
    // Avec `groupBy=day`, c'est la cible du jour (RG52).
    let targetKcal: Int?
    let daysWithTarget: Int
}

// Réponse de GET /appios/history : toutes les périodes de la plage, même vides, et le total.
struct HistorySummary: Equatable, Sendable {
    let from: LocalDate
    let to: LocalDate
    let groupBy: HistoryGroupBy
    let periods: [HistoryPeriod]
    let totals: HistoryPeriod
}

// Kcal brûlées d'un jour (schéma BurnedSummary) : `incomplete` si une séance n'a pas de calories (RG31).
struct BurnedSummary: Equatable, Sendable {
    let kcal: Decimal
    let sessions: Int
    let minutes: Int
    let incomplete: Bool

    static let zero = BurnedSummary(kcal: 0, sessions: 0, minutes: 0, incomplete: false)
}

// Détail complet d'un jour (GET /appios/history/days/{date}) pour l'écran Day detail.
// L'écran Repas garde sa propre lecture (`MealDay`), plus courte.
struct HistoryDay: Equatable, Sendable {
    let date: LocalDate
    let meals: [Meal]
    let consumed: NutritionTotals
    // Séances non ignorées, par heure de début croissante.
    let activities: [Activity]
    let burned: BurnedSummary
    // Énergie active de Santé, à part (RG40) ; nil sans consentement ou sans donnée.
    let activeEnergyKcal: Decimal?
    // Cible de ce jour-là (RG52), nil sans objectif.
    let calorieTarget: DayCalorieTarget?
    // Seulement avec un consentement actif (RG10).
    let weighIn: WeighIn?

    var isEmpty: Bool { meals.isEmpty && activities.isEmpty }
}
