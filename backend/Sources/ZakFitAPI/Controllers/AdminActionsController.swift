import Fluent
import Foundation
import Vapor

/// /backoffice/admin-actions : journal des actions d'administration (RG48)
struct AdminActionsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.get("admin-actions", use: index)
    }

    // MARK: - Fonctions backoffice seules

    /// UC32 à UC35, RG48. Du plus récent au plus ancien, paginé ; ni nom ni email de la cible.
    @Sendable
    func index(req: Request) async throws -> PageDTO<AdminActionResponseDTO> {
        var action: AdminActionKind?
        if let raw = req.queryText("action") {
            guard let value = AdminActionKind(rawValue: raw) else { throw AdminError.invalidAction }
            action = value
        }
        var targetKind: AdminTargetKind?
        if let raw = req.queryText("targetKind") {
            guard let value = AdminTargetKind(rawValue: raw) else { throw AdminError.invalidTargetKind }
            targetKind = value
        }
        let from = try req.queryLocalDate("from")
        let to = try req.queryLocalDate("to")
        if let from, let to, to < from { throw AdminError.rangeOrder }
        let (page, per) = try req.pageRequest()
        let filter = AdminActionFilter(action: action, targetKind: targetKind, adminID: try req.queryUUID("adminID"),
                                       from: from, to: to, page: page, per: per)
        return try await AdminActionService.list(filter, on: req.db)
    }
}
