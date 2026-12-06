import Fluent
import Foundation
import SQLKit

/// Tableau de bord global du back-office (UC36, US33, RG45, RG47, RG52, RG53).
/// Agrégats en SQL écrit à la main, paramètres liés seulement. Seuls les comptes de rôle `user` comptent
/// (hypothèse H24). Aucune donnée individuelle ne sort d'ici (RG45) : les répartitions sont comptées en SQL,
/// puis masquées (RG47).
enum AdminStatsService {
    /// RG47 : un groupe de moins de 5 personnes est masqué
    static let minGroupSize = 5

    /// Tranches d'âge, toujours renvoyées dans cet ordre (05-contrat-api.md §5)
    static let ageBands = ["18-29", "30-44", "45+"]

    static func stats(from: LocalDate, to: LocalDate, granularity: StatsGranularity, now: Date,
                      on db: any Database) async throws -> AdminStatsResponseDTO {
        let sql = db as! any SQLDatabase
        // Les instants (inscriptions, connexions) se lisent en jours UTC : l'administrateur n'a pas de fuseau
        let start = from.utcStart
        let end = to.adding(days: 1).utcStart

        // MARK: Comptes et connexions (RG53)
        let accounts = try await sql.raw("""
            SELECT COUNT(*) AS total,
                   CAST(COALESCE(SUM(created_at >= \(bind: start) AND created_at < \(bind: end)), 0) AS SIGNED) AS registered,
                   CAST(COALESCE(SUM(status = 'active'
                        OR (status = 'blocked' AND blocked_until IS NOT NULL AND blocked_until <= \(bind: now))), 0) AS SIGNED) AS active,
                   CAST(COALESCE(SUM(status = 'blocked'
                        AND (blocked_until IS NULL OR blocked_until > \(bind: now))), 0) AS SIGNED) AS blocked,
                   CAST(COALESCE(SUM(status = 'suspended'), 0) AS SIGNED) AS suspended
            FROM `user` WHERE role = 'user'
            """).first()
        let logins = try await sql.raw("""
            SELECT COUNT(*) AS logins, COUNT(DISTINCT l.id_user) AS active_users
            FROM login_event l JOIN `user` u ON u.id_user = l.id_user
            WHERE u.role = 'user' AND l.logged_in_at >= \(bind: start) AND l.logged_in_at < \(bind: end)
            """).first()
        let loginCount = try logins?.decode(column: "logins", as: Int.self) ?? 0
        let activeUsers = try logins?.decode(column: "active_users", as: Int.self) ?? 0
        // Hypothèse H10 : à 0,1 près, 0,5 vers le haut (212 / 14 = 15,14 → 15,1)
        let average = activeUsers == 0 ? Decimal(0) : (Decimal(loginCount) / Decimal(activeUsers)).rounded(scale: 1)

        return AdminStatsResponseDTO(
            from: from, to: to, granularity: granularity, minGroupSize: minGroupSize,
            users: .init(total: try accounts?.decode(column: "total", as: Int.self) ?? 0,
                         registeredInPeriod: try accounts?.decode(column: "registered", as: Int.self) ?? 0,
                         activeInPeriod: activeUsers,
                         byStatus: .init(active: try accounts?.decode(column: "active", as: Int.self) ?? 0,
                                         blocked: try accounts?.decode(column: "blocked", as: Int.self) ?? 0,
                                         suspended: try accounts?.decode(column: "suspended", as: Int.self) ?? 0)),
            logins: .init(total: loginCount, averagePerActiveUser: average),
            meals: try await meals(from: from, to: to, on: sql),
            activities: try await activities(from: from, to: to, on: sql),
            goals: try await goals(from: from, to: to, now: now, on: db),
            series: try await series(from: from, to: to, granularity: granularity, on: sql),
            distributions: try await distributions(now: now, on: sql))
    }

    // MARK: - Repas et séances (RG38 : jours locaux figés)

    /// Repas de la plage par type, les quatre types toujours présents, dans l'ordre d'une journée
    private static func meals(from: LocalDate, to: LocalDate, on sql: any SQLDatabase) async throws -> AdminStatsResponseDTO.Meals {
        var counts: [String: Int] = [:]
        for row in try await sql.raw("""
            SELECT m.meal_type, COUNT(*) AS n
            FROM meal m JOIN `user` u ON u.id_user = m.id_user
            WHERE u.role = 'user' AND m.eaten_on BETWEEN \(bind: from) AND \(bind: to)
            GROUP BY m.meal_type
            """).all() {
            counts[try row.decode(column: "meal_type", as: String.self)] = try row.decode(column: "n", as: Int.self)
        }
        let byType = MealType.allCases.map { AdminStatsResponseDTO.CountByKey(key: $0.rawValue, count: counts[$0.rawValue] ?? 0) }
        return .init(total: byType.map(\.count).reduce(0, +), byType: byType)
    }

    /// Séances non ignorées de la plage (RG33) par catégorie, toutes les catégories présentes,
    /// de la plus pratiquée à la moins pratiquée, puis par code
    private static func activities(from: LocalDate, to: LocalDate, on sql: any SQLDatabase) async throws -> AdminStatsResponseDTO.Activities {
        let byCategory = try await sql.raw("""
            SELECT c.id_activity_category, c.code, COALESCE(x.n, 0) AS n, COALESCE(x.minutes, 0) AS minutes
            FROM activity_category c
            LEFT JOIN (SELECT t.id_activity_category, COUNT(*) AS n, CAST(SUM(a.duration_min) AS SIGNED) AS minutes
                       FROM activity a
                       JOIN activity_type t ON t.id_activity_type = a.id_activity_type
                       JOIN `user` u ON u.id_user = a.id_user
                       WHERE u.role = 'user' AND a.is_ignored = FALSE
                         AND a.performed_on BETWEEN \(bind: from) AND \(bind: to)
                       GROUP BY t.id_activity_category) x ON x.id_activity_category = c.id_activity_category
            ORDER BY n DESC, c.code
            """).all().map {
                AdminStatsResponseDTO.CategoryCount(activityCategoryID: try $0.decode(column: "id_activity_category", as: UUID.self),
                                                    code: try $0.decode(column: "code", as: String.self),
                                                    count: try $0.decode(column: "n", as: Int.self),
                                                    minutes: try $0.decode(column: "minutes", as: Int.self))
            }
        return .init(total: byCategory.map(\.count).reduce(0, +), totalMinutes: byCategory.map(\.minutes).reduce(0, +),
                     byCategory: byCategory)
    }

    // MARK: - Objectifs

    private static func goals(from: LocalDate, to: LocalDate, now: Date, on db: any Database) async throws -> AdminStatsResponseDTO.Goals {
        let sql = db as! any SQLDatabase
        var modes: [String: Int] = [:]
        for row in try await sql.raw("""
            SELECT g.mode, COUNT(*) AS n FROM calorie_goal g JOIN `user` u ON u.id_user = g.id_user
            WHERE u.role = 'user' GROUP BY g.mode
            """).all() {
            modes[try row.decode(column: "mode", as: String.self)] = try row.decode(column: "n", as: Int.self)
        }
        let calorie = try await calorieDays(from: from, to: to, on: db)
        let activity = try await activityGoalPeriods(from: from, to: to, now: now, on: sql)
        return .init(calorieGoalModes: .init(computed: modes[CalorieGoalMode.computed.rawValue] ?? 0,
                                             manual: modes[CalorieGoalMode.manual.rawValue] ?? 0),
                     usersWithActivityGoals: activity.users,
                     activityGoalPeriodsEvaluated: activity.evaluated,
                     activityGoalPeriodsReached: activity.reached,
                     loggedDays: calorie.logged,
                     loggedDaysWithinCalorieTarget: calorie.within)
    }

    /// Couples utilisateur-jour avec au moins un repas, et parmi eux ceux « dans l'objectif » : consommé de 90 à 110 %
    /// de la cible du jour, bornes incluses (décision du 30/11, `HistoryService.isWithinTarget`).
    ///
    /// Cible de plusieurs comptes : la sous-requête `GoalService.targetSQL` donne la version du jour avec le repli sur la
    /// plus ancienne version (RG52). Le premier jour local de chaque compte (`GoalService.accountStart`, décision 4) est
    /// appliqué ensuite en Swift : MariaDB n'a pas les tables de fuseaux qu'il faudrait à `CONVERT_TZ`, et la même
    /// fonction que l'historique de l'app donne le même résultat, jour par jour. Un jour sans cible n'est pas « dans
    /// l'objectif ».
    private static func calorieDays(from: LocalDate, to: LocalDate, on db: any Database) async throws -> (logged: Int, within: Int) {
        let sql = db as! any SQLDatabase
        // Borne du compte neutralisée ici (un jour n'est jamais avant lui-même), appliquée plus bas
        let target = GoalService.targetSQL(.kcal, goalID: "g.id_calorie_goal", day: "m.eaten_on", accountStart: "m.eaten_on")
        let rows = try await sql.raw("""
            SELECT m.id_user, m.eaten_on AS day, COALESCE(SUM(mi.kcal), 0) AS kcal, \(target) AS target_kcal
            FROM meal m
            JOIN `user` u ON u.id_user = m.id_user
            LEFT JOIN meal_item mi ON mi.id_meal = m.id_meal
            LEFT JOIN calorie_goal g ON g.id_user = m.id_user
            WHERE u.role = 'user' AND m.eaten_on BETWEEN \(bind: from) AND \(bind: to)
            GROUP BY m.id_user, m.eaten_on, g.id_calorie_goal
            """).all()
        let userIDs = Array(Set(try rows.map { try $0.decode(column: "id_user", as: UUID.self) }))
        guard !userIDs.isEmpty else { return (0, 0) }
        var accountStarts: [UUID: LocalDate] = [:]
        for user in try await User.query(on: db).filter(\.$id ~~ userIDs).all() {
            accountStarts[try user.requireID()] = GoalService.accountStart(user)
        }
        var within = 0
        for row in rows {
            let day = try row.decode(column: "day", as: LocalDate.self)
            guard let start = accountStarts[try row.decode(column: "id_user", as: UUID.self)], day >= start,
                  let targetKcal = try row.decode(column: "target_kcal", as: Int?.self) else { continue }
            if HistoryService.isWithinTarget(consumedKcal: try row.decode(column: "kcal", as: Decimal.self), targetKcal: targetKcal) {
                within += 1
            }
        }
        return (rows.count, within)
    }

    /// Objectifs d'activité : comptes qui en ont un valable au moins un jour de la plage, et périodes closes évaluées.
    /// Règles reprises de H14 (filtre « objectif atteint » du back-office), comptées ici par période :
    /// - objectif du jour : chaque jour clos de la plage où il était valable ;
    /// - objectif de la semaine : chaque semaine ISO close qui touche la plage, entière (hypothèse C7), évaluée une
    ///   seule fois par trio, avec la ligne valable le dimanche, ou le dernier jour où l'objectif existait s'il a été
    ///   supprimé avant (décision de Slimane du 04/12, M2) ; total de la semaine entière (H13) ;
    /// - objectif par séance : chaque jour clos de la plage où il était valable et où le compte a une séance de sa
    ///   catégorie ; atteint si la meilleure séance du jour l'atteint.
    /// Une période est close quand elle finit avant le jour local du compte. Séances ignorées exclues (RG33),
    /// kcal non renseignées non comptées (RG40).
    private static func activityGoalPeriods(from: LocalDate, to: LocalDate, now: Date,
                                            on sql: any SQLDatabase) async throws -> (users: Int, evaluated: Int, reached: Int) {
        let weeksStart = from.isoWeekStart
        let weeksEnd = to.isoWeekStart.adding(days: 6)
        let goals = try await sql.raw("""
            SELECT g.id_user, g.metric, g.period, g.target_value, g.id_activity_category, g.valid_from, g.valid_to, u.time_zone
            FROM activity_goal g JOIN `user` u ON u.id_user = g.id_user
            WHERE u.role = 'user' AND g.valid_from <= \(bind: weeksEnd) AND (g.valid_to IS NULL OR g.valid_to >= \(bind: weeksStart))
            """).all()
        guard !goals.isEmpty else { return (0, 0, 0) }
        let userIDs = Array(Set(try goals.map { try $0.decode(column: "id_user", as: UUID.self) }))

        struct DayTotals {
            let userID: UUID
            let day: LocalDate
            let categoryID: UUID
            let sessions: Int
            let minutes: Int
            let kcal: Decimal
            let best: Decimal?
        }
        let days = try await sql.raw("""
            SELECT a.id_user, a.performed_on, t.id_activity_category, COUNT(*) AS sessions,
                   CAST(SUM(a.duration_min) AS SIGNED) AS minutes, COALESCE(SUM(a.kcal), 0) AS kcal, MAX(a.kcal) AS best
            FROM activity a JOIN activity_type t ON t.id_activity_type = a.id_activity_type
            WHERE a.is_ignored = FALSE AND a.performed_on BETWEEN \(bind: weeksStart) AND \(bind: weeksEnd)
              AND a.id_user IN (\(binds: userIDs))
            GROUP BY a.id_user, a.performed_on, t.id_activity_category
            """).all().map {
                DayTotals(userID: try $0.decode(column: "id_user", as: UUID.self),
                          day: try $0.decode(column: "performed_on", as: LocalDate.self),
                          categoryID: try $0.decode(column: "id_activity_category", as: UUID.self),
                          sessions: try $0.decode(column: "sessions", as: Int.self),
                          minutes: try $0.decode(column: "minutes", as: Int.self),
                          kcal: try $0.decode(column: "kcal", as: Decimal.self),
                          best: try $0.decode(column: "best", as: Decimal?.self))
            }

        // Début de chaque ligne d'objectif de la semaine, par trio : une ligne n'est évaluée sur une semaine que si
        // aucune autre ligne du même trio ne commence plus tard dans cette semaine (les lignes d'un trio se suivent)
        var weekLineStarts: [WeekGoalKey: [LocalDate]] = [:]
        for goal in goals {
            guard try goal.decode(column: "period", as: GoalPeriod.self) == .week else { continue }
            weekLineStarts[try WeekGoalKey(goal), default: []].append(try goal.decode(column: "valid_from", as: LocalDate.self))
        }

        var users = Set<UUID>()
        var evaluated = 0
        var reached = 0
        for goal in goals {
            let userID = try goal.decode(column: "id_user", as: UUID.self)
            let metric = try goal.decode(column: "metric", as: GoalMetric.self)
            let period = try goal.decode(column: "period", as: GoalPeriod.self)
            let target = Decimal(try goal.decode(column: "target_value", as: Int.self))
            let categoryID = try goal.decode(column: "id_activity_category", as: UUID?.self)
            let validFrom = try goal.decode(column: "valid_from", as: LocalDate.self)
            let validTo = try goal.decode(column: "valid_to", as: LocalDate?.self)
            let zone = TimeZone(identifier: try goal.decode(column: "time_zone", as: String.self)) ?? TimeZone(identifier: "Europe/Paris")!
            let today = LocalDate(now, in: zone)
            if validFrom <= to && (validTo ?? to) >= from { users.insert(userID) }

            let rows = days.filter { $0.userID == userID && (categoryID == nil || $0.categoryID == categoryID) }
            func value(_ rows: [DayTotals]) -> Decimal {
                switch metric {
                case .sessions: Decimal(rows.reduce(0) { $0 + $1.sessions })
                case .minutes: Decimal(rows.reduce(0) { $0 + $1.minutes })
                case .kcal: rows.reduce(Decimal(0)) { $0 + $1.kcal }
                }
            }

            switch period {
            case .week:
                let lineStarts = weekLineStarts[try WeekGoalKey(goal), default: []]
                var monday = weeksStart
                while monday <= to {
                    let sunday = monday.adding(days: 6)
                    let replacedThisWeek = lineStarts.contains { $0 > validFrom && $0 <= sunday }
                    if sunday < today && validFrom <= sunday && (validTo ?? sunday) >= monday && !replacedThisWeek {
                        evaluated += 1
                        if value(rows.filter { $0.day >= monday && $0.day <= sunday }) >= target { reached += 1 }
                    }
                    monday = monday.adding(days: 7)
                }
            case .day, .session:
                // Jours clos de la plage où l'objectif était valable
                let first = max(from, validFrom)
                let last = min(to, validTo ?? to, today.adding(days: -1))
                guard first <= last else { continue }
                for offset in 0...first.days(to: last) {
                    let day = first.adding(days: offset)
                    let dayRows = rows.filter { $0.day == day }
                    if period == .day {
                        evaluated += 1
                        if value(dayRows) >= target { reached += 1 }
                    } else if !dayRows.isEmpty {
                        evaluated += 1
                        if (dayRows.compactMap(\.best).max() ?? 0) >= target { reached += 1 }
                    }
                }
            }
        }
        return (users.count, evaluated, reached)
    }

    // MARK: - Séries

    /// Premier jour de la période qui contient `day`
    static func periodStart(of day: LocalDate, _ granularity: StatsGranularity) -> LocalDate {
        switch granularity {
        case .day: day
        case .week: day.isoWeekStart
        case .month: day.monthStart
        }
    }

    private static func nextPeriodStart(after start: LocalDate, _ granularity: StatsGranularity) -> LocalDate {
        switch granularity {
        case .day: start.adding(days: 1)
        case .week: start.adding(days: 7)
        case .month: start.month == 12 ? LocalDate(year: start.year + 1, month: 1, day: 1)!
            : LocalDate(year: start.year, month: start.month + 1, day: 1)!
        }
    }

    /// Expression SQL du premier jour de la période d'un jour, tirée d'une liste fermée
    private static func bucket(_ day: SQLQueryString, _ granularity: StatsGranularity) -> SQLQueryString {
        switch granularity {
        case .day: day
        case .week: "(\(day) - INTERVAL WEEKDAY(\(day)) DAY)"
        case .month: "(\(day) - INTERVAL (DAYOFMONTH(\(day)) - 1) DAY)"
        }
    }

    /// Hypothèse C7 : périodes entières, même celles que la plage coupe (la première semaine d'une plage qui commence
    /// un dimanche part du lundi d'avant) ; toutes les périodes, même vides. Inscriptions et connexions en jours UTC,
    /// repas et séances en jours locaux figés (RG38).
    private static func series(from: LocalDate, to: LocalDate, granularity: StatsGranularity,
                               on sql: any SQLDatabase) async throws -> [AdminStatsResponseDTO.SeriesPoint] {
        let first = periodStart(of: from, granularity)
        let lastStart = periodStart(of: to, granularity)
        let end = nextPeriodStart(after: lastStart, granularity)
        let lastDay = end.adding(days: -1)

        var registrations: [LocalDate: Int] = [:]
        for row in try await sql.raw("""
            SELECT \(bucket("DATE(created_at)", granularity)) AS p, COUNT(*) AS n FROM `user`
            WHERE role = 'user' AND created_at >= \(bind: first.utcStart) AND created_at < \(bind: end.utcStart)
            GROUP BY p
            """).all() {
            registrations[try row.decode(column: "p", as: LocalDate.self)] = try row.decode(column: "n", as: Int.self)
        }
        var logins: [LocalDate: (Int, Int)] = [:]
        for row in try await sql.raw("""
            SELECT \(bucket("DATE(l.logged_in_at)", granularity)) AS p, COUNT(*) AS n, COUNT(DISTINCT l.id_user) AS active_users
            FROM login_event l JOIN `user` u ON u.id_user = l.id_user
            WHERE u.role = 'user' AND l.logged_in_at >= \(bind: first.utcStart) AND l.logged_in_at < \(bind: end.utcStart)
            GROUP BY p
            """).all() {
            logins[try row.decode(column: "p", as: LocalDate.self)] = (try row.decode(column: "n", as: Int.self),
                                                                       try row.decode(column: "active_users", as: Int.self))
        }
        var meals: [LocalDate: Int] = [:]
        for row in try await sql.raw("""
            SELECT \(bucket("m.eaten_on", granularity)) AS p, COUNT(*) AS n
            FROM meal m JOIN `user` u ON u.id_user = m.id_user
            WHERE u.role = 'user' AND m.eaten_on BETWEEN \(bind: first) AND \(bind: lastDay)
            GROUP BY p
            """).all() {
            meals[try row.decode(column: "p", as: LocalDate.self)] = try row.decode(column: "n", as: Int.self)
        }
        var activities: [LocalDate: Int] = [:]
        for row in try await sql.raw("""
            SELECT \(bucket("a.performed_on", granularity)) AS p, COUNT(*) AS n
            FROM activity a JOIN `user` u ON u.id_user = a.id_user
            WHERE u.role = 'user' AND a.is_ignored = FALSE AND a.performed_on BETWEEN \(bind: first) AND \(bind: lastDay)
            GROUP BY p
            """).all() {
            activities[try row.decode(column: "p", as: LocalDate.self)] = try row.decode(column: "n", as: Int.self)
        }

        var points: [AdminStatsResponseDTO.SeriesPoint] = []
        var start = first
        while start <= lastStart {
            points.append(.init(periodStart: start, registrations: registrations[start] ?? 0, logins: logins[start]?.0 ?? 0,
                                activeUsers: logins[start]?.1 ?? 0, meals: meals[start] ?? 0, activities: activities[start] ?? 0))
            start = nextPeriodStart(after: start, granularity)
        }
        return points
    }

    // MARK: - Répartitions (RG47)

    /// Comptées en SQL sur le profil de santé des comptes au consentement actif, à l'instant de la requête.
    /// Âge (RG12) : année en cours (UTC, l'administrateur n'a pas de fuseau) moins l'année de naissance.
    /// Un champ vide exclut le profil de cette répartition seulement (hypothèse H23).
    private static func distributions(now: Date, on sql: any SQLDatabase) async throws -> AdminStatsResponseDTO.Distributions {
        let year = LocalDate(now, in: TimeZone(identifier: "UTC")!).year
        let consenting: SQLQueryString = """
            FROM health_profile hp JOIN `user` u ON u.id_user = hp.id_user
            WHERE u.role = 'user'
              AND EXISTS (SELECT 1 FROM health_consent hc WHERE hc.id_user = hp.id_user AND hc.withdrawn_at IS NULL)
            """
        var counts: [String: [String: Int]] = [:]
        for row in try await sql.raw("""
            SELECT 'age' AS d, CASE WHEN \(bind: year) - hp.birth_year >= 45 THEN '45+'
                                    WHEN \(bind: year) - hp.birth_year >= 30 THEN '30-44'
                                    ELSE '18-29' END AS k, COUNT(*) AS n
            \(consenting) AND hp.birth_year IS NOT NULL GROUP BY k
            UNION ALL
            SELECT 'sex', hp.sex, COUNT(*) \(consenting) AND hp.sex IS NOT NULL GROUP BY hp.sex
            UNION ALL
            SELECT 'orientation', hp.goal_orientation, COUNT(*) \(consenting) AND hp.goal_orientation IS NOT NULL
            GROUP BY hp.goal_orientation
            """).all() {
            counts[try row.decode(column: "d", as: String.self), default: [:]][try row.decode(column: "k", as: String.self)]
                = try row.decode(column: "n", as: Int.self)
        }
        return .init(ageBands: distribution(ageBands, counts: counts["age"] ?? [:]),
                     sex: distribution([Sex.female, .male].map(\.rawValue), counts: counts["sex"] ?? [:]),
                     goalOrientation: distribution([GoalOrientation.lose, .maintain, .gain].map(\.rawValue),
                                                   counts: counts["orientation"] ?? [:]))
    }

    /// RG47 (05-contrat-api.md §5) : tous les groupes, dans l'ordre de `keys`, même vides.
    /// - total sous 5 : répartition masquée entièrement (`total` et chaque `count` à null, tout `masked`) ;
    /// - groupe vide (0) affiché, groupe de 1 à 4 masqué ;
    /// - si un seul groupe est masqué, le plus petit des autres groupes non vides l'est aussi (le premier dans l'ordre
    ///   à égalité), pour qu'on ne le déduise pas du total.
    static func distribution(_ keys: [String], counts: [String: Int]) -> AdminStatsResponseDTO.Distribution {
        let values = keys.map { counts[$0] ?? 0 }
        let total = values.reduce(0, +)
        guard total >= minGroupSize else {
            return .init(total: nil, masked: true, groups: keys.map { .init(key: $0, count: nil, masked: true) })
        }
        var masked = values.map { $0 > 0 && $0 < minGroupSize }
        if masked.filter({ $0 }).count == 1,
           let smallest = values.indices.filter({ !masked[$0] && values[$0] > 0 }).min(by: { values[$0] < values[$1] }) {
            masked[smallest] = true
        }
        return .init(total: total, masked: false, groups: keys.indices.map {
            .init(key: keys[$0], count: masked[$0] ? nil : values[$0], masked: masked[$0])
        })
    }
}

/// Trio d'un objectif d'activité de la semaine (compte, mesure, catégorie), lu dans une ligne `activity_goal`.
/// Sert à n'évaluer qu'une ligne par semaine, dans les statistiques et le filtre « objectif atteint » (M2).
struct WeekGoalKey: Hashable {
    let userID: UUID
    let metric: GoalMetric
    let categoryID: UUID?

    init(_ row: any SQLRow) throws {
        userID = try row.decode(column: "id_user", as: UUID.self)
        metric = try row.decode(column: "metric", as: GoalMetric.self)
        categoryID = try row.decode(column: "id_activity_category", as: UUID?.self)
    }
}
