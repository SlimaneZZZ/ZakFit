import Fluent
import Foundation
import SQLKit

/// Filtres et tri de la liste des utilisateurs du back-office (UC31)
struct AdminUserFilter: Sendable {
    enum Sort: String, Sendable {
        case createdAt, lastName, email, status, activitiesCount, lastLoginAt
    }

    let status: UserStatus?
    let role: UserRole?
    let search: String?
    /// Jours UTC sur `created_at`, bornes incluses : l'administrateur n'a pas de fuseau dans le modèle
    let registeredFrom: LocalDate?
    let registeredTo: LocalDate?
    let minActivities: Int?
    let maxActivities: Int?
    let goalReached: Bool?
    let sort: Sort
    let ascending: Bool
    let page: Int
    let per: Int
}

/// Comptes vus par l'administrateur (UC31 à UC33, RG06, RG07, RG43 à RG45, RG48, RG53).
/// Aucune donnée de santé individuelle ne sort d'ici (RG45).
enum AdminUserService {
    // MARK: - Lecture

    /// UC31 : liste filtrée, triée sur une colonne d'une liste fermée, paginée
    static func list(_ filter: AdminUserFilter, now: Date, on db: any Database) async throws -> PageDTO<AdminUserSummaryDTO> {
        let sql = db as! any SQLDatabase
        var conditions: SQLQueryString = "1 = 1"
        if let status = filter.status { conditions += " AND x.status = \(bind: status.rawValue)" }
        if let role = filter.role { conditions += " AND x.role = \(bind: role.rawValue)" }
        if let text = filter.search {
            // Collation utf8mb4_unicode_ci : ni la casse ni les accents ne comptent. Les jokers du texte sont échappés.
            let pattern = "%" + FoodService.likeEscaped(text) + "%"
            conditions += """
                 AND (x.last_name LIKE \(bind: pattern) ESCAPE '!' OR x.first_name LIKE \(bind: pattern) ESCAPE '!'
                      OR x.email LIKE \(bind: pattern) ESCAPE '!'
                      OR CONCAT(x.first_name, ' ', x.last_name) LIKE \(bind: pattern) ESCAPE '!'
                      OR CONCAT(x.last_name, ' ', x.first_name) LIKE \(bind: pattern) ESCAPE '!')
                """
        }
        if let from = filter.registeredFrom { conditions += " AND x.created_at >= \(bind: from.utcStart)" }
        if let to = filter.registeredTo { conditions += " AND x.created_at < \(bind: to.adding(days: 1).utcStart)" }
        if let min = filter.minActivities { conditions += " AND x.activities_count >= \(bind: min)" }
        if let max = filter.maxActivities { conditions += " AND x.activities_count <= \(bind: max)" }
        if let reached = filter.goalReached {
            let ids = Array(try await usersWithReachedGoal(now: now, on: db))
            switch (reached, ids.isEmpty) {
            case (true, true): conditions += " AND 1 = 0"
            case (true, false): conditions += " AND x.id_user IN (\(binds: ids))"
            case (false, true): break
            case (false, false): conditions += " AND x.id_user NOT IN (\(binds: ids))"
            }
        }

        let total = try await sql.raw("SELECT COUNT(*) AS n FROM (\(summaryQuery(now: now))) x WHERE \(conditions)")
            .first()?.decode(column: "n", as: Int.self) ?? 0

        // Colonne du tri tirée d'une liste fermée, jamais du texte de la requête ; l'identifiant départage les égalités
        let column: SQLQueryString = switch filter.sort {
        case .createdAt: "x.created_at"
        case .lastName: "x.last_name"
        case .email: "x.email"
        case .status: "x.status"
        case .activitiesCount: "x.activities_count"
        case .lastLoginAt: "x.last_login_at"
        }
        let direction: SQLQueryString = filter.ascending ? "ASC" : "DESC"
        let rows = try await sql.raw("""
            SELECT x.* FROM (\(summaryQuery(now: now))) x WHERE \(conditions)
            ORDER BY \(column) \(direction), x.id_user \(direction)
            LIMIT \(bind: filter.per) OFFSET \(bind: (filter.page - 1) * filter.per)
            """).all()
        return PageDTO(items: try await summaries(rows, on: sql), metadata: .init(page: filter.page, per: filter.per, total: total))
    }

    /// UC31 : la ligne de la liste et des compteurs d'usage. Compte inconnu : 404.
    static func show(userID: UUID, now: Date, on db: any Database) async throws -> AdminUserDetailDTO {
        let sql = db as! any SQLDatabase
        let summary = try await summary(userID: userID, now: now, on: db)
        let row = try await sql.raw("""
            SELECT (SELECT COUNT(*) FROM meal WHERE id_user = \(bind: userID)) AS meals,
                   (SELECT COUNT(*) FROM favorite_meal WHERE id_user = \(bind: userID)) AS favorites,
                   (SELECT COUNT(*) FROM food WHERE id_user = \(bind: userID)) AS custom_foods
            """).first()
        return AdminUserDetailDTO(summary,
                                  mealsCount: try row?.decode(column: "meals", as: Int.self) ?? 0,
                                  favoriteMealsCount: try row?.decode(column: "favorites", as: Int.self) ?? 0,
                                  customFoodsCount: try row?.decode(column: "custom_foods", as: Int.self) ?? 0)
    }

    static func summary(userID: UUID, now: Date, on db: any Database) async throws -> AdminUserSummaryDTO {
        let sql = db as! any SQLDatabase
        let rows = try await sql.raw("""
            SELECT x.* FROM (\(summaryQuery(now: now))) x WHERE x.id_user = \(bind: userID)
            """).all()
        guard let summary = try await summaries(rows, on: sql).first else { throw AdminError.userNotFound }
        return summary
    }

    // MARK: - Écritures

    /// UC33, RG07, RG43, RG48. Même service que la suppression par l'utilisateur, sans mot de passe.
    /// La ligne `delete_user` est écrite dans la même transaction que la suppression.
    static func delete(userID: UUID, admin: User, now: Date, on database: any Database) async throws {
        guard userID != (try admin.requireID()) else { throw UsersError.adminCannotDeleteSelf }
        do {
            try await database.transaction { db in
                let target = try await lockedUser(userID, on: db)
                // Décision 3 de Slimane (04/12) : le compte d'un administrateur ne se supprime pas d'ici
                guard target.role != .admin else { throw AdminError.targetIsAdmin }
                try await AdminActionService.log(.deleteUser, .user, targetID: userID, admin: admin, now: now, on: db)
                // Transaction imbriquée : FluentMySQLDatabase.transaction réutilise la connexion quand
                // `inTransaction` est vrai (vérifié dans fluent-mysql-driver, et par un test). Le contrôle RG48 du
                // service (journal de la cible) annule aussi la ligne du journal écrite juste avant.
                try await AccountDeletionService.delete(userID: userID, on: db)
            }
        } catch where String(reflecting: error).contains("fk_admin_action_user") {
            // La cible a reçu une ligne de journal entre le contrôle et la suppression : la clé RESTRICT tranche
            throw UsersError.hasAdminActions
        }
    }

    /// UC32, RG06, RG07, RG48. Le compte cible est verrouillé : deux changements simultanés passent l'un après l'autre.
    static func updateStatus(userID: UUID, _ dto: UpdateUserStatusDTO, admin: User, now: Date,
                             on database: any Database) async throws -> AdminUserSummaryDTO {
        if let until = dto.blockedUntil {
            guard dto.status == .blocked else { throw AdminError.blockedUntilWithoutBlock }
            guard until > now else { throw AdminError.blockedUntilInPast }
        }
        guard userID != (try admin.requireID()) else { throw AdminError.cannotChangeOwnStatus }
        try await database.transaction { db in
            let target = try await lockedUser(userID, on: db)
            // Décision 3 de Slimane (04/12) : un administrateur ne bloque ni ne suspend un autre administrateur
            guard target.role != .admin || dto.status == .active else { throw AdminError.targetIsAdmin }
            // Hypothèse H7 : un blocage échu est levé d'abord, puis le statut est comparé
            _ = target.liftExpiredBlock(now: now)
            guard target.status != dto.status else { throw AdminError.statusUnchanged }
            target.status = dto.status
            target.blockedUntil = dto.status == .blocked ? dto.blockedUntil : nil
            target.updatedAt = now
            try await target.save(on: db)
            let action: AdminActionKind = switch dto.status {
            case .blocked: .block
            case .suspended: .suspend
            case .active: .reactivate
            }
            try await AdminActionService.log(action, .user, targetID: userID, admin: admin, now: now, on: db)
        }
        return try await summary(userID: userID, now: now, on: database)
    }

    // MARK: - Outils

    /// Compte verrouillé jusqu'à la fin de la transaction ; inconnu : 404
    private static func lockedUser(_ userID: UUID, on db: any Database) async throws -> User {
        guard try await (db as! any SQLDatabase).raw("""
            SELECT id_user FROM `user` WHERE id_user = \(bind: userID) FOR UPDATE
            """).first() != nil, let user = try await User.find(userID, on: db) else { throw AdminError.userNotFound }
        return user
    }

    /// Une ligne par compte, avec les compteurs calculés : sert de table dérivée `x` aux filtres et aux tris
    private static func summaryQuery(now: Date) -> SQLQueryString {
        let since = now.addingTimeInterval(-30 * 24 * 3600)
        return """
            SELECT u.id_user, u.last_name, u.first_name, u.email, u.role, u.status, u.blocked_until, u.created_at,
                   (SELECT COUNT(*) FROM activity a WHERE a.id_user = u.id_user AND a.is_ignored = FALSE) AS activities_count,
                   (SELECT cg.mode FROM calorie_goal cg WHERE cg.id_user = u.id_user) AS calorie_goal_mode,
                   (SELECT MAX(l.logged_in_at) FROM login_event l WHERE l.id_user = u.id_user) AS last_login_at,
                   (SELECT COUNT(*) FROM login_event l
                    WHERE l.id_user = u.id_user AND l.logged_in_at > \(bind: since)) AS logins_last_30_days
            FROM `user` u
            """
    }

    /// Lignes de `summaryQuery`, avec les objectifs d'activité en cours de chaque compte (une requête pour la page)
    private static func summaries(_ rows: [any SQLRow], on sql: any SQLDatabase) async throws -> [AdminUserSummaryDTO] {
        let ids = try rows.map { try $0.decode(column: "id_user", as: UUID.self) }
        var goals: [UUID: [AdminActivityGoalSummaryDTO]] = [:]
        if !ids.isEmpty {
            for row in try await sql.raw("""
                SELECT g.id_user, g.metric, g.period, g.target_value, g.id_activity_category, c.code
                FROM activity_goal g LEFT JOIN activity_category c ON c.id_activity_category = g.id_activity_category
                WHERE g.valid_to IS NULL AND g.id_user IN (\(binds: ids))
                ORDER BY g.metric, g.period, c.code, g.id_activity_goal
                """).all() {
                goals[try row.decode(column: "id_user", as: UUID.self), default: []].append(AdminActivityGoalSummaryDTO(
                    metric: try row.decode(column: "metric", as: GoalMetric.self),
                    period: try row.decode(column: "period", as: GoalPeriod.self),
                    activityCategoryID: try row.decode(column: "id_activity_category", as: UUID?.self),
                    activityCategoryCode: try row.decode(column: "code", as: String?.self),
                    targetValue: try row.decode(column: "target_value", as: Int.self)))
            }
        }
        return try rows.map { row in
            let id = try row.decode(column: "id_user", as: UUID.self)
            return AdminUserSummaryDTO(
                id: id,
                lastName: try row.decode(column: "last_name", as: String.self),
                firstName: try row.decode(column: "first_name", as: String.self),
                email: try row.decode(column: "email", as: String.self),
                role: try row.decode(column: "role", as: UserRole.self),
                status: try row.decode(column: "status", as: UserStatus.self),
                blockedUntil: try row.decode(column: "blocked_until", as: Date?.self),
                createdAt: try row.decode(column: "created_at", as: Date.self),
                activitiesCount: try row.decode(column: "activities_count", as: Int.self),
                calorieGoalMode: try row.decode(column: "calorie_goal_mode", as: String?.self).flatMap(CalorieGoalMode.init(rawValue:)),
                activityGoals: goals[id] ?? [],
                lastLoginAt: try row.decode(column: "last_login_at", as: Date?.self),
                loginsLast30Days: try row.decode(column: "logins_last_30_days", as: Int.self))
        }
    }

    // MARK: - Filtre « objectif atteint »

    /// Comptes qui ont atteint au moins un objectif d'activité sur la dernière semaine ISO complète (05-contrat-api.md §5).
    /// La semaine est celle du compte : la dernière close dans son fuseau, en jours locaux comme `performed_on` et comme
    /// les statistiques (relecture du 04/12, M3). Hypothèse H14 :
    /// - objectif de la semaine : total de la semaine entière, jugé avec la seule ligne valable le dimanche, ou le dernier
    ///   jour où l'objectif existait s'il a été supprimé avant (décision de Slimane du 04/12, M2) ;
    /// - objectif du jour : chaque jour de la semaine où il était valable est atteint ;
    /// - objectif par séance : chaque jour avec une séance de sa catégorie, où il était valable, a une séance qui l'atteint.
    /// Les séances ignorées ne comptent pas, ni les kcal non renseignées (RG40).
    static func usersWithReachedGoal(now: Date, on db: any Database) async throws -> Set<UUID> {
        let sql = db as! any SQLDatabase
        /// Lundi et dimanche de la dernière semaine close dans un fuseau
        func lastClosedWeek(_ zone: TimeZone) -> (start: LocalDate, end: LocalDate) {
            let start = LocalDate(now, in: zone).isoWeekStart.adding(days: -7)
            return (start, start.adding(days: 6))
        }
        // Le jour local d'un fuseau est à un jour au plus du jour UTC : fenêtre qui couvre toutes ces semaines
        let utcToday = LocalDate(now, in: TimeZone(identifier: "UTC")!)
        let windowStart = utcToday.adding(days: -1).isoWeekStart.adding(days: -7)
        let windowEnd = utcToday.adding(days: 1).isoWeekStart.adding(days: -1)
        let goals = try await sql.raw("""
            SELECT g.id_user, g.metric, g.period, g.target_value, g.id_activity_category, g.valid_from, g.valid_to, u.time_zone
            FROM activity_goal g JOIN `user` u ON u.id_user = g.id_user
            WHERE g.valid_from <= \(bind: windowEnd) AND (g.valid_to IS NULL OR g.valid_to >= \(bind: windowStart))
            """).all()
        guard !goals.isEmpty else { return [] }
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
            WHERE a.is_ignored = FALSE AND a.performed_on BETWEEN \(bind: windowStart) AND \(bind: windowEnd)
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

        // Début de chaque ligne d'objectif de la semaine, par trio (voir AdminStatsService.activityGoalPeriods)
        var weekLineStarts: [WeekGoalKey: [LocalDate]] = [:]
        for goal in goals {
            guard try goal.decode(column: "period", as: GoalPeriod.self) == .week else { continue }
            weekLineStarts[try WeekGoalKey(goal), default: []].append(try goal.decode(column: "valid_from", as: LocalDate.self))
        }

        var reached = Set<UUID>()
        for goal in goals {
            let userID = try goal.decode(column: "id_user", as: UUID.self)
            guard !reached.contains(userID) else { continue }
            let zone = TimeZone(identifier: try goal.decode(column: "time_zone", as: String.self)) ?? TimeZone(identifier: "Europe/Paris")!
            let (start, end) = lastClosedWeek(zone)
            let lineFrom = try goal.decode(column: "valid_from", as: LocalDate.self)
            let lineTo = try goal.decode(column: "valid_to", as: LocalDate?.self)
            // Ligne valable au moins un jour de la semaine du compte
            guard lineFrom <= end && (lineTo ?? end) >= start else { continue }
            let metric = try goal.decode(column: "metric", as: GoalMetric.self)
            let period = try goal.decode(column: "period", as: GoalPeriod.self)
            let target = Decimal(try goal.decode(column: "target_value", as: Int.self))
            let categoryID = try goal.decode(column: "id_activity_category", as: UUID?.self)
            let validFrom = max(start, lineFrom)
            let validTo = min(end, lineTo ?? end)
            let rows = days.filter {
                $0.userID == userID && $0.day >= start && $0.day <= end && (categoryID == nil || $0.categoryID == categoryID)
            }

            func value(_ rows: [DayTotals]) -> Decimal {
                switch metric {
                case .sessions: Decimal(rows.reduce(0) { $0 + $1.sessions })
                case .minutes: Decimal(rows.reduce(0) { $0 + $1.minutes })
                case .kcal: rows.reduce(Decimal(0)) { $0 + $1.kcal }
                }
            }
            let isReached: Bool
            switch period {
            case .week:
                // Une autre ligne du trio commence plus tard dans la semaine : c'est elle qui juge la semaine
                let replaced = weekLineStarts[try WeekGoalKey(goal), default: []].contains { $0 > lineFrom && $0 <= end }
                isReached = !replaced && value(rows) >= target
            case .day:
                isReached = (0...validFrom.days(to: validTo)).allSatisfy { offset in
                    let day = validFrom.adding(days: offset)
                    return value(rows.filter { $0.day == day }) >= target
                }
            case .session:
                let byDay = Dictionary(grouping: rows.filter { $0.day >= validFrom && $0.day <= validTo }, by: \.day)
                isReached = !byDay.isEmpty && byDay.values.allSatisfy { dayRows in
                    (dayRows.compactMap(\.best).max() ?? 0) >= target
                }
            }
            if isReached { reached.insert(userID) }
        }
        return reached
    }
}
