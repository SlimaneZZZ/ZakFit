import Fluent
import Foundation
import Vapor

/// /backoffice/users : liste, fiche, statut et suppression des comptes (UC31 à UC33)
struct AdminUsersController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let users = routes.grouped("users")
        users.get(use: index)
        users.get(":userID", use: show)
        users.delete(":userID", use: delete)
        users.patch(":userID", "status", use: updateStatus)
    }

    // MARK: - Fonctions backoffice seules

    /// UC31, US31, RG44, RG45, RG53. Liste paginée, filtrée et triée, sans donnée de santé individuelle.
    @Sendable
    func index(req: Request) async throws -> PageDTO<AdminUserSummaryDTO> {
        var status: UserStatus?
        if let raw = req.queryText("status") {
            guard let value = UserStatus(rawValue: raw) else { throw AdminError.invalidStatus }
            status = value
        }
        var role: UserRole?
        if let raw = req.queryText("role") {
            guard let value = UserRole(rawValue: raw) else { throw AdminError.invalidRole }
            role = value
        }
        let registeredFrom = try req.queryLocalDate("registeredFrom")
        let registeredTo = try req.queryLocalDate("registeredTo")
        if let registeredFrom, let registeredTo, registeredTo < registeredFrom { throw AdminError.registeredRangeOrder }
        func count(_ name: String) throws -> Int? {
            guard let raw = req.queryText(name) else { return nil }
            guard let value = Int(raw), value >= 0 else { throw AdminError.invalidActivitiesBound(name) }
            return value
        }
        let minActivities = try count("minActivities")
        let maxActivities = try count("maxActivities")
        if let minActivities, let maxActivities, minActivities > maxActivities { throw AdminError.activitiesBoundsOrder }
        var goalReached: Bool?
        if req.queryText("goalReached") != nil { goalReached = try req.queryBool("goalReached", default: false) }
        var sort = AdminUserFilter.Sort.createdAt
        if let raw = req.queryText("sort") {
            guard let value = AdminUserFilter.Sort(rawValue: raw) else { throw AdminError.invalidUserSort }
            sort = value
        }
        var ascending = false
        if let raw = req.queryText("order") {
            guard raw == "asc" || raw == "desc" else { throw AdminError.invalidOrder }
            ascending = raw == "asc"
        }
        let (page, per) = try req.pageRequest()
        let filter = AdminUserFilter(
            status: status, role: role, search: try req.querySearch(2...100, error: AdminError.invalidUserSearch),
            registeredFrom: registeredFrom, registeredTo: registeredTo,
            minActivities: minActivities, maxActivities: maxActivities, goalReached: goalReached,
            sort: sort, ascending: ascending, page: page, per: per)
        return try await AdminUserService.list(filter, now: req.application.clock.now(), on: req.db)
    }

    /// UC31, RG45. Mêmes champs que la liste, plus des compteurs d'usage.
    @Sendable
    func show(req: Request) async throws -> AdminUserDetailDTO {
        try await AdminUserService.show(userID: try req.uuidParameter("userID"), now: req.application.clock.now(), on: req.db)
    }

    /// UC33, US31, RG07, RG43, RG48. Soi-même, un autre administrateur, ou un compte qui a un journal : 409.
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let admin = try req.auth.require(User.self)
        try await AdminUserService.delete(userID: try req.uuidParameter("userID"), admin: admin,
                                          now: req.application.clock.now(), on: req.db)
        return .noContent
    }

    /// UC32, US31, RG06, RG07, RG48. Soi-même, un autre administrateur (blocage ou suspension) ou un statut identique : 409.
    @Sendable
    func updateStatus(req: Request) async throws -> AdminUserSummaryDTO {
        let admin = try req.auth.require(User.self)
        let userID = try req.uuidParameter("userID")
        let dto = try req.content.decode(UpdateUserStatusDTO.self)
        return try await AdminUserService.updateStatus(userID: userID, dto, admin: admin,
                                                       now: req.application.clock.now(), on: req.db)
    }
}
