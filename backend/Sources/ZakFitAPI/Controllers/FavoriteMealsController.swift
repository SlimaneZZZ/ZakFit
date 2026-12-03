import Fluent
import Foundation
import Vapor

/// /appios/favorite-meals : repas favoris, recalculés avec les valeurs actuelles des aliments (UC15, UC17)
struct FavoriteMealsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let favorites = routes.grouped("favorite-meals")
        favorites.get(use: index)
        favorites.post(use: create)
        favorites.get(":favoriteMealID", use: show)
        favorites.patch(":favoriteMealID", use: update)
        favorites.delete(":favoriteMealID", use: delete)
    }

    // MARK: - Fonctions appios seules

    /// UC15, UC17, US14, RG27. Triés par nom.
    @Sendable
    func index(req: Request) async throws -> [FavoriteMealResponseDTO] {
        let user = try req.auth.require(User.self)
        return try await FavoriteMealService.list(user: user, on: req.db)
    }

    /// UC17, US14, RG20, RG27. Nom unique pour l'utilisateur : 409 sinon.
    @Sendable
    func create(req: Request) async throws -> Response {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(CreateFavoriteMealDTO.self)
        let favorite = try await FavoriteMealService.create(dto, user: user, now: req.application.clock.now(), on: req.db)
        return try await favorite.encodeResponse(status: .created, for: req)
    }

    /// UC15, US14, RG27. Lignes avec leurs valeurs actuelles, pour préremplir un repas.
    @Sendable
    func show(req: Request) async throws -> FavoriteMealResponseDTO {
        let user = try req.auth.require(User.self)
        return try await FavoriteMealService.show(favoriteID: try req.uuidParameter("favoriteMealID"), user: user, on: req.db)
    }

    /// UC17, US14, RG27
    @Sendable
    func update(req: Request) async throws -> FavoriteMealResponseDTO {
        let user = try req.auth.require(User.self)
        let favoriteID = try req.uuidParameter("favoriteMealID")
        let dto = try req.content.decode(UpdateFavoriteMealDTO.self)
        return try await FavoriteMealService.update(favoriteID: favoriteID, dto, user: user, on: req.db)
    }

    /// UC17, US14, RG09, RG27
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let user = try req.auth.require(User.self)
        try await FavoriteMealService.delete(favoriteID: try req.uuidParameter("favoriteMealID"), user: user, on: req.db)
        return .noContent
    }
}
