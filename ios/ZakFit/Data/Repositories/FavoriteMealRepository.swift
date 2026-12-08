import Foundation

protocol FavoriteMealRepository: Sendable {
    // GET /appios/favorite-meals : les favoris de l'utilisateur, triés par nom.
    func favorites() async throws -> [FavoriteMeal]
    // GET /appios/favorite-meals/{id} : lignes recalculées avec les valeurs actuelles (RG27), pour préremplir un repas.
    func favorite(id: UUID) async throws -> FavoriteMeal
    // POST /appios/favorite-meals. 409 → AppError.conflict(reason: .favoriteNameTaken), ou `.favoriteArchivedFood`
    // si une ligne porte un aliment archivé depuis l'affichage (APIClient.conflictReason).
    func createFavorite(name: String, lines: [MealLineInput]) async throws -> FavoriteMeal
    // PATCH /appios/favorite-meals/{id} avec le seul nom. 409 si le nom est pris.
    func renameFavorite(id: UUID, to name: String) async throws -> FavoriteMeal
    // DELETE /appios/favorite-meals/{id} (204) : suppression réelle, la confirmation est faite par l'écran.
    func deleteFavorite(id: UUID) async throws
}

struct APIFavoriteMealRepository: FavoriteMealRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func favorites() async throws -> [FavoriteMeal] {
        let response: [FavoriteMealResponse] = try await client.send(.favoriteMeals())
        return response.map(\.favorite)
    }

    func favorite(id: UUID) async throws -> FavoriteMeal {
        let response: FavoriteMealResponse = try await client.send(.favoriteMeal(id: id))
        return response.favorite
    }

    func createFavorite(name: String, lines: [MealLineInput]) async throws -> FavoriteMeal {
        let body = CreateFavoriteMealRequest(name: FavoriteMealName.trimmed(name), lines: lines)
        let response: FavoriteMealResponse = try await client.send(.createFavoriteMeal(body))
        return response.favorite
    }

    func renameFavorite(id: UUID, to name: String) async throws -> FavoriteMeal {
        let body = RenameFavoriteMealRequest(name: FavoriteMealName.trimmed(name))
        let response: FavoriteMealResponse = try await client.send(.renameFavoriteMeal(id: id, body))
        return response.favorite
    }

    func deleteFavorite(id: UUID) async throws {
        _ = try await client.perform(.deleteFavoriteMeal(id: id))
    }
}
