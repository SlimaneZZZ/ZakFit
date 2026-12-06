import Fluent
import Foundation
import SQLKit

/// Objectifs d'activité et leurs versions (RG37). Une modification clôt la ligne en cours (`valid_to` = veille du
/// jour local) et en crée une nouvelle, pour qu'un bilan passé se compare à l'objectif qui s'appliquait ce jour-là.
/// Un objectif d'un autre utilisateur répond 404 (RG09).
enum ActivityGoalService {
    // MARK: - Lecture

    /// UC21 : les objectifs en cours, plus les versions closes avec `includeClosed`
    static func list(user: User, includeClosed: Bool, on db: any Database) async throws -> [ActivityGoalResponseDTO] {
        var condition: SQLQueryString = "g.id_user = \(bind: try user.requireID())"
        if !includeClosed { condition += " AND g.valid_to IS NULL" }
        return try await (db as! any SQLDatabase).raw("""
            SELECT \(columns) \(joins) WHERE \(condition)
            ORDER BY g.valid_from DESC, g.created_at DESC, g.id_activity_goal
            """).all().map(response)
    }

    /// RG37, RG38 : objectifs valables le jour donné (tableau de bord)
    static func valid(on day: LocalDate, userID: UUID, on db: any Database) async throws -> [ActivityGoal] {
        try await ActivityGoal.query(on: db)
            .filter(\.$userID == userID)
            .filter(\.$validFrom <= day)
            .group(.or) { $0.filter(\.$validTo == nil).filter(\.$validTo >= day) }
            .sort(\.$validFrom)
            .sort(\.$createdAt)
            .all()
    }

    // MARK: - Écriture

    /// UC21, RG37 : `validFrom` vaut le jour local courant. Un objectif en cours pour le même trio : 409.
    static func create(_ dto: CreateActivityGoalDTO, user: User, now: Date, on database: any Database) async throws -> ActivityGoalResponseDTO {
        try checkTarget(dto.targetValue)
        guard dto.period != .session || dto.metric == .kcal else { throw ActivityGoalsError.sessionNeedsKcal }
        let userID = try user.requireID()
        return try await uniqueCurrentGoal {
            try await database.transaction { db in
                if let categoryID = dto.activityCategoryID {
                    let exists = try await (db as! any SQLDatabase).raw("""
                        SELECT COUNT(*) AS n FROM activity_category WHERE id_activity_category = \(bind: categoryID)
                        """).first()?.decode(column: "n", as: Int.self) ?? 0
                    guard exists > 0 else { throw ActivityGoalsError.categoryNotFound }
                }
                // Contrôle lisible ; deux créations simultanées sont départagées par l'index unique
                var current = ActivityGoal.query(on: db)
                    .filter(\.$userID == userID)
                    .filter(\.$metric == dto.metric)
                    .filter(\.$period == dto.period)
                    .filter(\.$validTo == nil)
                current = if let categoryID = dto.activityCategoryID {
                    current.filter(\.$activityCategoryID == categoryID)
                } else {
                    current.filter(\.$activityCategoryID == nil)
                }
                guard try await current.count() == 0 else { throw ActivityGoalsError.alreadyCurrent }

                let goal = ActivityGoal(metric: dto.metric, period: dto.period, activityCategoryID: dto.activityCategoryID,
                                        targetValue: dto.targetValue, validFrom: LocalDate(now, in: user.zone),
                                        userID: userID, now: now)
                try await goal.create(on: db)
                return try await response(goalID: try goal.requireID(), userID: userID, on: db)
            }
        }
    }

    /// UC21, RG37 : nouvelle version à partir du jour local. Une ligne commencée le jour même (ou plus tard, après un
    /// changement de fuseau) est modifiée sur place : la clore donnerait `valid_to` avant `valid_from`.
    /// Une valeur identique ne crée pas de version.
    static func update(goalID: UUID, _ dto: UpdateActivityGoalDTO, user: User, now: Date,
                       on database: any Database) async throws -> ActivityGoalResponseDTO {
        try checkTarget(dto.targetValue)
        let userID = try user.requireID()
        let today = LocalDate(now, in: user.zone)
        return try await uniqueCurrentGoal {
            try await database.transaction { db in
                let goal = try await ownGoal(goalID, userID: userID, on: db)
                guard goal.validTo == nil else { throw ActivityGoalsError.alreadyClosed }
                guard dto.targetValue != goal.targetValue else {
                    return try await response(goalID: goalID, userID: userID, on: db)
                }
                if goal.validFrom >= today {
                    goal.targetValue = dto.targetValue
                    try await goal.save(on: db)
                    return try await response(goalID: goalID, userID: userID, on: db)
                }
                // La ligne close d'abord : l'index unique n'admet qu'une ligne en cours par trio
                goal.validTo = today.adding(days: -1)
                try await goal.save(on: db)
                let next = ActivityGoal(metric: goal.metric, period: goal.period, activityCategoryID: goal.activityCategoryID,
                                        targetValue: dto.targetValue, validFrom: today, userID: userID, now: now)
                try await next.create(on: db)
                return try await response(goalID: try next.requireID(), userID: userID, on: db)
            }
        }
    }

    /// UC21, RG37 : l'objectif est clos à la veille, pour que les bilans passés gardent leur référence.
    /// Commencé le jour même (ou plus tard), il est supprimé.
    static func delete(goalID: UUID, user: User, now: Date, on database: any Database) async throws {
        let userID = try user.requireID()
        let today = LocalDate(now, in: user.zone)
        try await database.transaction { db in
            let goal = try await ownGoal(goalID, userID: userID, on: db)
            guard goal.validTo == nil else { throw ActivityGoalsError.alreadyClosed }
            if goal.validFrom >= today {
                try await goal.delete(on: db)
            } else {
                goal.validTo = today.adding(days: -1)
                try await goal.save(on: db)
            }
        }
    }

    // MARK: - Outils

    /// RG37 : entier strictement positif, dans les bornes de la colonne INT
    private static func checkTarget(_ value: Int) throws {
        guard (1...Int(Int32.max)).contains(value) else { throw ActivityGoalsError.invalidTarget }
    }

    /// Deux écritures simultanées du même trio : l'index unique de la base tranche, 409 et jamais 500
    private static func uniqueCurrentGoal<T>(_ write: () async throws -> T) async throws -> T {
        do {
            return try await write()
        } catch where String(reflecting: error).contains("uq_activity_goal") {
            throw ActivityGoalsError.alreadyCurrent
        }
    }

    /// Objectif de l'utilisateur, verrouillé jusqu'à la fin de la transaction ; celui d'un autre répond 404 (RG09)
    private static func ownGoal(_ goalID: UUID, userID: UUID, on db: any Database) async throws -> ActivityGoal {
        _ = try await (db as! any SQLDatabase).raw("""
            SELECT id_activity_goal FROM activity_goal WHERE id_activity_goal = \(bind: goalID) AND id_user = \(bind: userID) FOR UPDATE
            """).first()
        guard let goal = try await ActivityGoal.query(on: db)
            .filter(\.$id == goalID)
            .filter(\.$userID == userID)
            .first() else { throw ActivityGoalsError.notFound }
        return goal
    }

    private static let columns: SQLQueryString = """
        g.id_activity_goal, g.metric, g.period, g.target_value, g.valid_from, g.valid_to, g.created_at,
        g.id_activity_category, c.code AS category_code
        """

    private static let joins: SQLQueryString = """
        FROM activity_goal g
        LEFT JOIN activity_category c ON c.id_activity_category = g.id_activity_category
        """

    private static func response(goalID: UUID, userID: UUID, on db: any Database) async throws -> ActivityGoalResponseDTO {
        guard let row = try await (db as! any SQLDatabase).raw("""
            SELECT \(columns) \(joins) WHERE g.id_activity_goal = \(bind: goalID) AND g.id_user = \(bind: userID)
            """).first() else { throw ActivityGoalsError.notFound }
        return try response(row)
    }

    private static func response(_ row: any SQLRow) throws -> ActivityGoalResponseDTO {
        ActivityGoalResponseDTO(
            id: try row.decode(column: "id_activity_goal", as: UUID.self),
            metric: try row.decode(column: "metric", as: GoalMetric.self),
            period: try row.decode(column: "period", as: GoalPeriod.self),
            activityCategoryID: try row.decode(column: "id_activity_category", as: UUID?.self),
            activityCategoryCode: try row.decode(column: "category_code", as: String?.self),
            targetValue: try row.decode(column: "target_value", as: Int.self),
            validFrom: try row.decode(column: "valid_from", as: LocalDate.self),
            validTo: try row.decode(column: "valid_to", as: LocalDate?.self),
            createdAt: try row.decode(column: "created_at", as: Date.self))
    }
}
