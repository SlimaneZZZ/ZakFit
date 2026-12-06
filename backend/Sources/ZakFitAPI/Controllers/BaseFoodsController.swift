import Fluent
import Foundation
import Vapor

/// /backoffice/foods : aliments de base et leurs unités (UC34). Un aliment personnalisé répond 404 (RG19).
struct BaseFoodsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let foods = routes.grouped("foods")
        foods.get(use: index)
        foods.post(use: create)
        foods.get(":foodID", use: show)
        foods.patch(":foodID", use: update)
        foods.delete(":foodID", use: delete)
        foods.post(":foodID", "portions", use: createPortion)
        foods.delete(":foodID", "portions", ":foodPortionID", use: deletePortion)
    }

    // MARK: - Fonctions backoffice seules

    /// UC34, RG19, RG46. Aliments de base seulement, actifs par défaut, avec leur nombre d'usages.
    @Sendable
    func index(req: Request) async throws -> PageDTO<AdminFoodSummaryDTO> {
        let (page, per) = try req.pageRequest()
        let search = BaseFoodSearch(text: try req.querySearch(2...100, error: FoodsError.invalidSearch),
                                    foodGroupID: try req.queryUUID("foodGroupID"), archived: try req.queryArchived(),
                                    lang: try req.queryLang(), page: page, per: per)
        return try await BaseFoodService.list(search, on: req.db)
    }

    /// UC34, US32, RG18 à RG21, RG46, RG48, RG49. Nom anglais et groupe obligatoires ; macros jusqu'à 100,5 g.
    @Sendable
    func create(req: Request) async throws -> Response {
        let admin = try req.auth.require(User.self)
        let dto = try req.content.decode(CreateBaseFoodDTO.self)
        let food = try await BaseFoodService.create(dto, admin: admin, now: req.application.clock.now(), on: req.db)
        return try await food.encodeResponse(status: .created, for: req)
    }

    /// UC34. Un aliment personnalisé répond 404 (RG19).
    @Sendable
    func show(req: Request) async throws -> BaseFoodDetailResponseDTO {
        try await BaseFoodService.show(foodID: try req.uuidParameter("foodID"), on: req.db)
    }

    /// UC34, US32, RG18, RG21, RG25, RG46, RG48. Contrôles sur l'état final ; `isArchived` archive ou désarchive.
    @Sendable
    func update(req: Request) async throws -> BaseFoodDetailResponseDTO {
        let admin = try req.auth.require(User.self)
        let foodID = try req.uuidParameter("foodID")
        let dto = try req.content.decode(UpdateBaseFoodDTO.self)
        return try await BaseFoodService.update(foodID: foodID, dto, admin: admin, now: req.application.clock.now(), on: req.db)
    }

    /// UC34, US32, RG46, RG48. Supprimé s'il n'a jamais servi, archivé sinon ; la réponse dit ce qui a été fait.
    @Sendable
    func delete(req: Request) async throws -> DeletionOutcomeDTO {
        let admin = try req.auth.require(User.self)
        return try await BaseFoodService.delete(foodID: try req.uuidParameter("foodID"), admin: admin,
                                                now: req.application.clock.now(), on: req.db)
    }

    /// UC34, RG20, RG48, RG49. Libellés français et anglais obligatoires.
    @Sendable
    func createPortion(req: Request) async throws -> Response {
        let admin = try req.auth.require(User.self)
        let foodID = try req.uuidParameter("foodID")
        let dto = try req.content.decode(CreateFoodPortionDTO.self)
        let portion = try await BaseFoodService.addPortion(foodID: foodID, dto, admin: admin,
                                                           now: req.application.clock.now(), on: req.db)
        return try await portion.encodeResponse(status: .created, for: req)
    }

    /// UC34, RG20, RG48. Une unité utilisée ne se supprime pas : 409.
    @Sendable
    func deletePortion(req: Request) async throws -> HTTPStatus {
        let admin = try req.auth.require(User.self)
        try await BaseFoodService.deletePortion(foodID: try req.uuidParameter("foodID"),
                                                portionID: try req.uuidParameter("foodPortionID"),
                                                admin: admin, now: req.application.clock.now(), on: req.db)
        return .noContent
    }
}
