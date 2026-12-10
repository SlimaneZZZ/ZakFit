import Foundation

// Repas favoris (UC15, UC17). Pendant la visite : aucun favori, et toute écriture refusée.
struct FavoriteMealService {
    private let apiClient: APIClient
    private let sessionStore: SessionStore?

    init(apiClient: APIClient, sessionStore: SessionStore? = nil) {
        self.apiClient = apiClient
        self.sessionStore = sessionStore
    }

    // Sans session (aperçus SwiftUI), le Service se comporte comme pendant la visite.
    private var isGuest: Bool {
        get async { await sessionStore?.isGuest ?? true }
    }

    // GET /appios/favorite-meals : les favoris de l'utilisateur, triés par nom.
    func favorites() async throws -> [FavoriteMeal] {
        if await isGuest { return [] }
        let response: [FavoriteMealResponse] = try await apiClient.request(path: "/appios/favorite-meals")
        return response.map(\.favorite)
    }

    // GET /appios/favorite-meals/{id} : lignes recalculées avec les valeurs actuelles (RG27), pour préremplir un repas.
    func favorite(id: UUID) async throws -> FavoriteMeal {
        guard await !isGuest else { throw AppError.notFound }
        let response: FavoriteMealResponse = try await apiClient.request(path: "/appios/favorite-meals/\(id.uuidString.lowercased())")
        return response.favorite
    }

    // POST /appios/favorite-meals. 409 → AppError.conflict(reason: .favoriteNameTaken), ou `.favoriteArchivedFood`
    // si une ligne porte un aliment archivé depuis l'affichage (APIClient.conflictReason).
    func createFavorite(name: String, lines: [MealLineInput]) async throws -> FavoriteMeal {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = CreateFavoriteMealRequest(name: FavoriteMealName.trimmed(name), lines: lines)
        let response: FavoriteMealResponse = try await apiClient.request(path: "/appios/favorite-meals", method: .post, body: body, conflictReason: .favoriteNameTaken)
        return response.favorite
    }

    // PATCH /appios/favorite-meals/{id} avec le seul nom. 409 si le nom est pris.
    func renameFavorite(id: UUID, to name: String) async throws -> FavoriteMeal {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = RenameFavoriteMealRequest(name: FavoriteMealName.trimmed(name))
        let response: FavoriteMealResponse = try await apiClient.request(
            path: "/appios/favorite-meals/\(id.uuidString.lowercased())",
            method: .patch,
            body: body,
            conflictReason: .favoriteNameTaken
        )
        return response.favorite
    }

    // DELETE /appios/favorite-meals/{id} (204) : suppression réelle, la confirmation est faite par l'écran.
    func deleteFavorite(id: UUID) async throws {
        guard await !isGuest else { throw AppError.actionDenied }
        try await apiClient.perform(path: "/appios/favorite-meals/\(id.uuidString.lowercased())", method: .delete)
    }
}
