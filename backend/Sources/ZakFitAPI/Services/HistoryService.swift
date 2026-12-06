import Fluent
import Foundation
import SQLKit

/// Historique par jour, semaine ou mois, et détail d'un jour (UC24, RG26, RG31, RG38, RG40, RG52).
/// Les repas sont rangés par `eaten_on` et les séances par `performed_on`, jours locaux figés (RG38).
/// La cible d'un jour est celle de sa version (GoalService), jamais un recalcul en direct.
enum HistoryService {
    // MARK: - Règles

    /// US22 (décision du 30/11) : un jour est « dans l'objectif » quand le consommé est compris entre 90 et 110 %
    /// de la cible du jour, bornes incluses. Pour 2 440 kcal : de 2 196 à 2 684 kcal. Même règle que la statistique
    /// d'administration ; l'app l'applique aux résumés par jour (`consumed.kcal` face à `targetKcal`).
    static func isWithinTarget(consumedKcal: Decimal, targetKcal: Int) -> Bool {
        let consumed = consumedKcal * 100
        return consumed >= Decimal(targetKcal) * 90 && consumed <= Decimal(targetKcal) * 110
    }

    /// RG40 : kcal des séances hors séances non renseignées ; `incomplete` si une séance l'est (RG31)
    static func burned(_ activities: [ActivityResponseDTO]) -> BurnedSummaryDTO {
        BurnedSummaryDTO(kcal: activities.compactMap(\.kcal).reduce(0, +),
                         sessions: activities.count,
                         minutes: activities.map(\.durationMin).reduce(0, +),
                         incomplete: activities.contains { $0.kcalStatus == .unknown })
    }

    // MARK: - Résumés

    /// UC24, US22 : toutes les périodes de la plage, même vides, coupées à la plage (RG38). Les jours futurs
    /// d'une plage acceptée restent vides (hypothèse H20).
    static func summary(user: User, from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy,
                        on db: any Database) async throws -> HistorySummaryResponseDTO {
        let days = try await dayRows(user: user, from: from, to: to, on: db)
        let periods = periods(from: from, to: to, groupBy: groupBy).map { start, end in
            summarize(days.filter { $0.key >= start && $0.key <= end }.map(\.value), start: start, end: end)
        }
        return HistorySummaryResponseDTO(from: from, to: to, groupBy: groupBy, periods: periods,
                                         totals: summarize(Array(days.values), start: nil, end: nil))
    }

    /// RG38 : bornes des périodes de la plage, la première et la dernière coupées à la plage
    static func periods(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) -> [(LocalDate, LocalDate)] {
        var result: [(LocalDate, LocalDate)] = []
        var start = from
        while start <= to {
            let natural: LocalDate = switch groupBy {
            case .day: start
            case .week: start.isoWeekStart.adding(days: 6)
            case .month: nextMonthStart(of: start).adding(days: -1)
            }
            let end = min(natural, to)
            result.append((start, end))
            start = end.adding(days: 1)
        }
        return result
    }

    private static func nextMonthStart(of day: LocalDate) -> LocalDate {
        day.month == 12 ? LocalDate(year: day.year + 1, month: 1, day: 1)! : LocalDate(year: day.year, month: day.month + 1, day: 1)!
    }

    /// Ce qu'un jour apporte aux résumés
    struct DayRow: Sendable {
        var consumed = NutritionTotalsDTO.zero
        var mealsCount = 0
        /// Cible du jour, lue seulement pour un jour qui a au moins un repas (décision du 04/12)
        var targetKcal: Int?
        var burnedKcal: Decimal = 0
        var incomplete = false
        var sessions = 0
        var minutes = 0
    }

    private static func summarize(_ days: [DayRow], start: LocalDate?, end: LocalDate?) -> HistoryPeriodSummaryDTO {
        let targets = days.filter { $0.mealsCount > 0 }.compactMap(\.targetKcal)
        return HistoryPeriodSummaryDTO(
            periodStart: start, periodEnd: end,
            consumed: days.map(\.consumed).total,
            burnedKcal: days.map(\.burnedKcal).reduce(0, +),
            burnedIncomplete: days.contains(where: \.incomplete),
            sessions: days.map(\.sessions).reduce(0, +),
            activityMinutes: days.map(\.minutes).reduce(0, +),
            mealsCount: days.map(\.mealsCount).reduce(0, +),
            daysLogged: days.filter { $0.mealsCount > 0 }.count,
            targetKcal: targets.isEmpty ? nil : targets.reduce(0, +),
            daysWithTarget: targets.count)
    }

    /// Sommes par jour local, en SQL écrit à la main (05-contrat-api.md §4) : repas et lignes par `eaten_on` avec la
    /// cible de la version du jour (GoalService.targetSQL), séances non ignorées par `performed_on`.
    private static func dayRows(user: User, from: LocalDate, to: LocalDate, on db: any Database) async throws -> [LocalDate: DayRow] {
        let sql = db as! any SQLDatabase
        let userID = try user.requireID()
        let target = GoalService.targetSQL(.kcal, goalID: "g.id_calorie_goal", day: "m.eaten_on",
                                           accountStart: "\(bind: GoalService.accountStart(user))")
        var rows: [LocalDate: DayRow] = [:]
        for row in try await sql.raw("""
            SELECT m.eaten_on AS day, COUNT(DISTINCT m.id_meal) AS meals,
                   COALESCE(SUM(mi.kcal), 0) AS kcal, COALESCE(SUM(mi.protein_g), 0) AS protein_g,
                   COALESCE(SUM(mi.carbs_g), 0) AS carbs_g, COALESCE(SUM(mi.fat_g), 0) AS fat_g,
                   \(target) AS target_kcal
            FROM meal m
            LEFT JOIN meal_item mi ON mi.id_meal = m.id_meal
            LEFT JOIN calorie_goal g ON g.id_user = m.id_user
            WHERE m.id_user = \(bind: userID) AND m.eaten_on BETWEEN \(bind: from) AND \(bind: to)
            GROUP BY m.eaten_on, g.id_calorie_goal
            """).all() {
            let day = try row.decode(column: "day", as: LocalDate.self)
            rows[day, default: DayRow()].consumed = NutritionTotalsDTO(
                kcal: try row.decode(column: "kcal", as: Decimal.self),
                proteinG: try row.decode(column: "protein_g", as: Decimal.self),
                carbsG: try row.decode(column: "carbs_g", as: Decimal.self),
                fatG: try row.decode(column: "fat_g", as: Decimal.self))
            rows[day]?.mealsCount = try row.decode(column: "meals", as: Int.self)
            rows[day]?.targetKcal = try row.decode(column: "target_kcal", as: Int?.self)
        }
        for row in try await sql.raw("""
            SELECT performed_on AS day, COUNT(*) AS sessions, CAST(SUM(duration_min) AS SIGNED) AS minutes,
                   COALESCE(SUM(kcal), 0) AS kcal, CAST(SUM(kcal_status = 'unknown') AS SIGNED) AS unknown
            FROM activity
            WHERE id_user = \(bind: userID) AND is_ignored = FALSE AND performed_on BETWEEN \(bind: from) AND \(bind: to)
            GROUP BY performed_on
            """).all() {
            let day = try row.decode(column: "day", as: LocalDate.self)
            rows[day, default: DayRow()].sessions = try row.decode(column: "sessions", as: Int.self)
            rows[day]?.minutes = try row.decode(column: "minutes", as: Int.self)
            rows[day]?.burnedKcal = try row.decode(column: "kcal", as: Decimal.self)
            rows[day]?.incomplete = try row.decode(column: "unknown", as: Int.self) > 0
        }
        return rows
    }

    // MARK: - Détail d'un jour

    /// UC24 : repas avec lignes et totaux, séances, kcal brûlées, énergie active à part, cible du jour, et pesée du
    /// jour seulement avec un consentement actif (RG10)
    static func day(_ day: LocalDate, user: User, on db: any Database) async throws -> HistoryDayResponseDTO {
        let userID = try user.requireID()
        let meals = try await MealService.list(MealFilter(from: day, to: day, mealType: nil, minKcal: nil, maxKcal: nil),
                                               user: user, on: db)
        let activities = try await activities(on: day, user: user, on: db)
        let consent = try await ConsentService.activeConsent(userID: userID, on: db) != nil
        return HistoryDayResponseDTO(
            date: day,
            meals: meals.days.flatMap(\.meals),
            consumed: meals.totals,
            activities: activities,
            burned: burned(activities),
            activeEnergyKcal: consent ? try await activeEnergy(on: day, userID: userID, on: db) : nil,
            calorieTarget: try await GoalService.target(for: user, on: day, on: db).map(DayCalorieTargetDTO.init),
            weighIn: consent ? try await WeighInService.list(user: user, from: day, to: day, on: db).first : nil)
    }

    /// Séances non ignorées d'un jour local, par heure de début croissante, lues page par page par ActivityService
    static func activities(on day: LocalDate, user: User, on db: any Database) async throws -> [ActivityResponseDTO] {
        var result: [ActivityResponseDTO] = []
        var page = 1
        while true {
            let filter = ActivityFilter(activityTypeID: nil, activityCategoryID: nil, minDuration: nil, from: day, to: day,
                                        sort: .dateAsc, lang: .fr, page: page, per: 100)
            let chunk = try await ActivityService.list(filter, user: user, on: db)
            result += chunk.items
            guard result.count < chunk.metadata.total, !chunk.items.isEmpty else { return result }
            page += 1
        }
    }

    /// RG40 : énergie active de Santé d'un jour, à lire seulement avec un consentement actif
    static func activeEnergy(on day: LocalDate, userID: UUID, on db: any Database) async throws -> Decimal? {
        try await DailyActiveEnergy.query(on: db)
            .filter(\.$userID == userID)
            .filter(\.$day == day)
            .first()?.kcal
    }
}
