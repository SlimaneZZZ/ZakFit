import Fluent
import Foundation
import SQLKit

/// Filtres du journal d'administration (UC32 à UC35)
struct AdminActionFilter: Sendable {
    let action: AdminActionKind?
    let targetKind: AdminTargetKind?
    let adminID: UUID?
    /// Jours UTC sur `performed_at`, bornes incluses : l'administrateur n'a pas de fuseau dans le modèle
    let from: LocalDate?
    let to: LocalDate?
    let page: Int
    let per: Int
}

/// Journal d'administration (RG48)
enum AdminActionService {
    /// Écrit une ligne du journal. Toujours appelé avec la connexion de la transaction de l'action :
    /// l'action et sa trace sont enregistrées ensemble, ou pas du tout.
    static func log(_ action: AdminActionKind, _ targetKind: AdminTargetKind, targetID: UUID,
                    admin: User, now: Date, on db: any Database) async throws {
        assert(db.inTransaction, "Le journal s'écrit dans la transaction de l'action")
        try await AdminAction(action: action, targetKind: targetKind, targetID: targetID,
                              adminID: try admin.requireID(), now: now).create(on: db)
    }

    /// Du plus récent au plus ancien. Le nom affiché est celui de l'administrateur, jamais celui de la cible.
    static func list(_ filter: AdminActionFilter, on db: any Database) async throws -> PageDTO<AdminActionResponseDTO> {
        let sql = db as! any SQLDatabase
        var conditions: SQLQueryString = "1 = 1"
        if let action = filter.action { conditions += " AND aa.action = \(bind: action.rawValue)" }
        if let kind = filter.targetKind { conditions += " AND aa.target_kind = \(bind: kind.rawValue)" }
        if let adminID = filter.adminID { conditions += " AND aa.id_user = \(bind: adminID)" }
        if let from = filter.from { conditions += " AND aa.performed_at >= \(bind: from.utcStart)" }
        if let to = filter.to { conditions += " AND aa.performed_at < \(bind: to.adding(days: 1).utcStart)" }

        let total = try await sql.raw("SELECT COUNT(*) AS n FROM admin_action aa WHERE \(conditions)")
            .first()?.decode(column: "n", as: Int.self) ?? 0
        let rows = try await sql.raw("""
            SELECT aa.id_admin_action, aa.action, aa.target_kind, aa.target_id, aa.performed_at, aa.id_user,
                   u.first_name, u.last_name
            FROM admin_action aa JOIN `user` u ON u.id_user = aa.id_user
            WHERE \(conditions)
            ORDER BY aa.performed_at DESC, aa.id_admin_action DESC
            LIMIT \(bind: filter.per) OFFSET \(bind: (filter.page - 1) * filter.per)
            """).all()
        let items = try rows.map { row in
            AdminActionResponseDTO(
                id: try row.decode(column: "id_admin_action", as: UUID.self),
                action: try row.decode(column: "action", as: AdminActionKind.self),
                targetKind: try row.decode(column: "target_kind", as: AdminTargetKind.self),
                targetID: try row.decode(column: "target_id", as: UUID.self),
                performedAt: try row.decode(column: "performed_at", as: Date.self),
                adminID: try row.decode(column: "id_user", as: UUID.self),
                adminFirstName: try row.decode(column: "first_name", as: String.self),
                adminLastName: try row.decode(column: "last_name", as: String.self))
        }
        return PageDTO(items: items, metadata: .init(page: filter.page, per: filter.per, total: total))
    }
}

extension LocalDate {
    /// Minuit UTC de ce jour : début d'un jour UTC des filtres du back-office
    var utcStart: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
}
