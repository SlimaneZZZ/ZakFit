import Foundation

// Réponses de GET /appios/history et du détail complet de GET /appios/history/days/{date} (UC24).
// `HistoryDayResponse` (écran Repas) reste tel quel : ce DTO-ci lit tous les champs du jour.

struct HistoryPeriodResponse: Decodable, Sendable {
    // Clés omises (et non null) dans `totals`.
    let periodStart: LocalDate?
    let periodEnd: LocalDate?
    let consumed: NutritionTotalsResponse
    let burnedKcal: Decimal
    let burnedIncomplete: Bool
    let sessions: Int
    let activityMinutes: Int
    let mealsCount: Int
    let daysLogged: Int
    let targetKcal: Int?
    let daysWithTarget: Int

    var period: HistoryPeriod {
        HistoryPeriod(
            start: periodStart,
            end: periodEnd,
            consumed: consumed.totals,
            burnedKcal: burnedKcal,
            burnedIncomplete: burnedIncomplete,
            sessions: sessions,
            activityMinutes: activityMinutes,
            mealsCount: mealsCount,
            daysLogged: daysLogged,
            targetKcal: targetKcal,
            daysWithTarget: daysWithTarget
        )
    }
}

struct HistorySummaryResponse: Decodable, Sendable {
    let from: LocalDate
    let to: LocalDate
    let groupBy: HistoryGroupBy
    let periods: [HistoryPeriodResponse]
    let totals: HistoryPeriodResponse

    var summary: HistorySummary {
        HistorySummary(from: from, to: to, groupBy: groupBy, periods: periods.map(\.period), totals: totals.period)
    }
}

struct BurnedSummaryResponse: Decodable, Sendable {
    let kcal: Decimal
    let sessions: Int
    let minutes: Int
    let incomplete: Bool

    var burned: BurnedSummary {
        BurnedSummary(kcal: kcal, sessions: sessions, minutes: minutes, incomplete: incomplete)
    }
}

struct HistoryDayDetailResponse: Decodable, Sendable {
    let date: LocalDate
    let meals: [MealResponse]
    let consumed: NutritionTotalsResponse
    let activities: [ActivityResponse]
    let burned: BurnedSummaryResponse
    let activeEnergyKcal: Decimal?
    let calorieTarget: DayCalorieTargetResponse?
    let weighIn: WeighInResponse?

    var day: HistoryDay {
        HistoryDay(
            date: date,
            meals: meals.map(\.meal),
            consumed: consumed.totals,
            activities: activities.map(\.activity),
            burned: burned.burned,
            activeEnergyKcal: activeEnergyKcal,
            calorieTarget: calorieTarget?.target,
            weighIn: weighIn?.weighIn
        )
    }
}
