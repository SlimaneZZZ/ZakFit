import Fluent
import Foundation
import Vapor

/// /backoffice/activity-types : types d'activité du Compendium (UC35)
struct AdminActivityTypesController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let types = routes.grouped("activity-types")
        types.get(use: index)
        types.post(use: create)
        types.get(":activityTypeID", use: show)
        types.patch(":activityTypeID", use: update)
        types.delete(":activityTypeID", use: delete)
    }

    // MARK: - Fonctions backoffice seules

    /// UC35, RG29, RG46. Avec les archivés si demandé ; filtre par catégorie et recherche par nom.
    @Sendable
    func index(req: Request) async throws -> PageDTO<ActivityTypeResponseDTO> {
        let (page, per) = try req.pageRequest()
        let search = AdminActivityTypeSearch(text: try req.querySearch(2...80, error: ActivityTypesError.invalidSearch),
                                             activityCategoryID: try req.queryUUID("activityCategoryID"),
                                             archived: try req.queryArchived(), lang: try req.queryLang(),
                                             page: page, per: per)
        return try await AdminActivityTypeService.list(search, on: req.db)
    }

    /// UC35, US32, RG29, RG48. Code du Compendium unique (409), MET recopié tel quel.
    @Sendable
    func create(req: Request) async throws -> Response {
        let admin = try req.auth.require(User.self)
        let dto = try req.content.decode(CreateActivityTypeDTO.self)
        let type = try await AdminActivityTypeService.create(dto, admin: admin, now: req.application.clock.now(), on: req.db)
        return try await type.encodeResponse(status: .created, for: req)
    }

    /// UC35, RG29
    @Sendable
    func show(req: Request) async throws -> ActivityTypeResponseDTO {
        try await AdminActivityTypeService.show(typeID: try req.uuidParameter("activityTypeID"), on: req.db)
    }

    /// UC35, US32, RG29, RG46, RG48. Le MET et le code ne se modifient jamais : les envoyer donne 400.
    @Sendable
    func update(req: Request) async throws -> ActivityTypeResponseDTO {
        let admin = try req.auth.require(User.self)
        let typeID = try req.uuidParameter("activityTypeID")
        let dto = try req.content.decode(UpdateActivityTypeDTO.self)
        return try await AdminActivityTypeService.update(typeID: typeID, dto, admin: admin,
                                                         now: req.application.clock.now(), on: req.db)
    }

    /// UC35, US32, RG46, RG48. Supprimé s'il n'a jamais servi, archivé sinon.
    @Sendable
    func delete(req: Request) async throws -> DeletionOutcomeDTO {
        let admin = try req.auth.require(User.self)
        return try await AdminActivityTypeService.delete(typeID: try req.uuidParameter("activityTypeID"), admin: admin,
                                                         now: req.application.clock.now(), on: req.db)
    }
}
