import Foundation

// Tableau de bord d'un jour (GET /appios/dashboard, UC23). Tous les chiffres viennent de l'API (RG26, RG41) :
// l'app n'applique aucun seuil, elle affiche les codes reçus et compose leur texte (RG49).
struct Dashboard: Equatable, Sendable {
    let date: LocalDate
    let consumed: NutritionTotals
    let mealsCount: Int
    // Cible du jour (RG52), nil sans objectif calorique.
    let calorieTarget: DayCalorieTarget?
    // Consommé − cible : négatif tant que l'objectif n'est pas atteint, nil sans cible.
    let balanceKcal: Decimal?
    // Vide sans cible. Ordre de l'API : protéines, glucides, lipides.
    let macros: [DashboardMacro]
    let burned: DashboardBurned
    // Énergie active de Santé, affichée à part (RG40). nil sans consentement ou sans donnée.
    let activeEnergyKcal: Decimal?
    // Minutes de toutes les séances de la semaine ISO du jour.
    let weekMinutes: Int
    let activityGoals: [DashboardActivityGoal]
    let alerts: [DashboardAlert]
    let recommendations: [DashboardRecommendation]
}

struct DashboardMacro: Equatable, Sendable, Identifiable {
    let macro: Macro
    let consumedG: Decimal
    let targetG: Int
    // À 0,1 près ; 0 si la cible vaut 0.
    let percent: Decimal

    var id: Macro { macro }
}

// Séances non ignorées du jour. Une séance sans kcal (`unknown`) rend le total incomplet (RG31).
struct DashboardBurned: Equatable, Sendable {
    let kcal: Decimal
    let sessions: Int
    let minutes: Int
    let incomplete: Bool
}

// Progression d'un objectif d'activité sur sa période (RG37).
struct DashboardActivityGoal: Equatable, Sendable, Identifiable {
    let id: UUID
    let metric: GoalMetric
    let period: GoalPeriod
    let categoryID: UUID?
    let targetValue: Int
    let periodStart: LocalDate
    let periodEnd: LocalDate
    let achievedValue: Decimal
    let percent: Decimal
    let reached: Bool
}

// Alertes calculées par l'API (RG41). Un code inconnu est écarté au décodage.
enum DashboardAlert: Equatable, Sendable {
    case calorieGoalExceeded(percent: Decimal, excessKcal: Decimal)
    case macroHigh(Macro, percent: Decimal)
    case macroLow(Macro, percent: Decimal)
}

// Conseils calculés par l'API : d'abord les macros manquantes, puis les suggestions d'activité.
enum DashboardRecommendation: Equatable, Sendable {
    case macroMissing(Macro, missingG: Decimal)
    // `kcal` nil sans poids connu.
    case activitySuggestion(goalID: UUID, typeID: UUID, minutes: Int, kcal: Decimal?)
}
