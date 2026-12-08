import Foundation

// Réponse de GET /appios/history/days/{date}. Seuls les champs utiles aux repas sont lus.
struct HistoryDayResponse: Decodable, Sendable {
    let date: LocalDate
    let meals: [MealResponse]
    let consumed: NutritionTotalsResponse
    let calorieTarget: DayCalorieTargetResponse?

    var day: MealDay {
        MealDay(
            date: date,
            meals: meals.map(\.meal),
            consumed: consumed.totals,
            calorieTarget: calorieTarget?.target
        )
    }
}

struct DayCalorieTargetResponse: Decodable, Sendable {
    let kcalTarget: Int
    let proteinGTarget: Int
    let carbsGTarget: Int
    let fatGTarget: Int
    let mode: CalorieGoalMode
    let effectiveFrom: LocalDate

    var target: DayCalorieTarget {
        DayCalorieTarget(
            kcal: kcalTarget,
            proteinG: proteinGTarget,
            carbsG: carbsGTarget,
            fatG: fatGTarget,
            mode: mode,
            effectiveFrom: effectiveFrom
        )
    }
}
