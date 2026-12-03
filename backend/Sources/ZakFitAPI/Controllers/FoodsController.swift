import Fluent
import Foundation
import Vapor

/// /appios/foods : recherche, aliments personnalisés et leurs unités (UC12, UC13)
struct FoodsController: RouteCollection {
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

    // MARK: - Fonctions appios seules

    /// UC12, US11, RG19, RG21, RG22, RG51. Recherche paginée, incompatibles exclus par défaut.
    @Sendable
    func index(req: Request) async throws -> PageDTO<FoodSummaryDTO> {
        let user = try req.auth.require(User.self)
        var text = req.queryText("search")?.trimmingCharacters(in: .whitespacesAndNewlines)
        if text?.isEmpty == true { text = nil }
        if let text, !(2...100).contains(text.count) { throw FoodsError.invalidSearch }
        var groupID: UUID?
        if let raw = req.queryText("foodGroupID") {
            guard let id = UUID(uuidString: raw) else { throw RequestError.invalidID("foodGroupID") }
            groupID = id
        }
        var lang = FoodSearch.Lang.fr
        if let raw = req.queryText("lang") {
            guard let value = FoodSearch.Lang(rawValue: raw) else { throw RequestError.invalidLang }
            lang = value
        }
        let (page, per) = try req.pageRequest()
        let search = FoodSearch(text: text,
                                includeIncompatible: try req.queryBool("includeIncompatible", default: false),
                                foodGroupID: groupID,
                                onlyCustom: try req.queryBool("onlyCustom", default: false),
                                lang: lang, page: page, per: per)
        return try await FoodService.search(search, user: user, on: req.db)
    }

    /// UC13, US12, RG18 à RG21. L'aliment n'est visible que par son créateur.
    @Sendable
    func create(req: Request) async throws -> Response {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(CreateCustomFoodDTO.self)
        let food = try await FoodService.create(dto, user: user, now: req.application.clock.now(), on: req.db)
        return try await food.encodeResponse(status: .created, for: req)
    }

    /// UC12, UC14. L'aliment personnalisé d'un autre utilisateur répond 404 (RG09).
    @Sendable
    func show(req: Request) async throws -> FoodDetailResponseDTO {
        let user = try req.auth.require(User.self)
        return try await FoodService.show(foodID: try req.uuidParameter("foodID"), user: user, on: req.db)
    }

    /// UC13, RG18, RG21, RG25. Aliment de base : 403. Aliment archivé : 409.
    @Sendable
    func update(req: Request) async throws -> FoodDetailResponseDTO {
        let user = try req.auth.require(User.self)
        let foodID = try req.uuidParameter("foodID")
        let dto = try req.content.decode(UpdateCustomFoodDTO.self)
        return try await FoodService.update(foodID: foodID, dto, user: user, on: req.db)
    }

    /// UC13, RG22. Supprimé s'il n'a jamais servi, archivé sinon ; la réponse dit ce qui a été fait.
    @Sendable
    func delete(req: Request) async throws -> DeletionOutcomeDTO {
        let user = try req.auth.require(User.self)
        return try await FoodService.delete(foodID: try req.uuidParameter("foodID"), user: user, on: req.db)
    }

    /// UC13, RG20, RG49
    @Sendable
    func createPortion(req: Request) async throws -> Response {
        let user = try req.auth.require(User.self)
        let foodID = try req.uuidParameter("foodID")
        let dto = try req.content.decode(CreateFoodPortionDTO.self)
        let portion = try await FoodService.addPortion(foodID: foodID, dto, user: user, on: req.db)
        return try await portion.encodeResponse(status: .created, for: req)
    }

    /// UC13, RG20. Une unité utilisée ne se supprime pas : 409.
    @Sendable
    func deletePortion(req: Request) async throws -> HTTPStatus {
        let user = try req.auth.require(User.self)
        try await FoodService.deletePortion(foodID: try req.uuidParameter("foodID"),
                                            portionID: try req.uuidParameter("foodPortionID"),
                                            user: user, on: req.db)
        return .noContent
    }
}
