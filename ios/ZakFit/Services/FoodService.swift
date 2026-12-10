import Foundation

// Aliments, allergènes et groupes. Pendant la visite, l'éditeur de repas n'ouvre pas : le catalogue reste vide.
struct FoodService {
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

    // GET /appios/foods : aliments de base et personnels, hors archivés. Incompatibles masqués sauf demande (RG21).
    func searchFoods(_ query: FoodSearchQuery) async throws -> Page<FoodSummary> {
        if await isGuest { return Page(items: [], page: query.page, per: query.per, total: 0) }
        let response: PageResponse<FoodSummaryResponse> = try await apiClient.request(path: "/appios/foods", query: Self.queryItems(query))
        return response.page(\.food)
    }

    // GET /appios/foods/{id} : un aliment archivé reste lisible ; celui d'un autre répond 404 (RG09).
    func food(id: UUID) async throws -> FoodDetail {
        guard await !isGuest else { throw AppError.notFound }
        let response: FoodDetailResponse = try await apiClient.request(path: "/appios/foods/\(id.uuidString.lowercased())")
        return response.food
    }

    // GET /appios/allergens : les 14 allergènes réglementaires (RG17).
    func allergens() async throws -> [Allergen] {
        if await isGuest { return [] }
        let response: [AllergenResponse] = try await apiClient.request(path: "/appios/allergens")
        return response.map(\.allergen)
    }

    // GET /appios/food-groups : les groupes de CIQUAL, pour classer un aliment personnalisé (facultatif, RG19).
    func foodGroups() async throws -> [FoodGroup] {
        if await isGuest { return [] }
        let response: [FoodGroupResponse] = try await apiClient.request(path: "/appios/food-groups")
        return response.map(\.group)
    }

    // POST /appios/foods : aliment personnalisé (UC13). 400 si un contrôle échoue (RG18), avec la raison de l'API.
    func createFood(_ draft: CustomFoodDraft) async throws -> FoodDetail {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: FoodDetailResponse = try await apiClient.request(path: "/appios/foods", method: .post, body: CreateCustomFoodRequest(draft))
        return response.food
    }

    // DELETE /appios/foods/{id} : supprimé, ou archivé s'il sert déjà à un repas ou un favori (RG22).
    func deleteFood(id: UUID) async throws -> FoodDeletionOutcome {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: DeletionOutcomeResponse = try await apiClient.request(path: "/appios/foods/\(id.uuidString.lowercased())", method: .delete)
        return response.outcome
    }

    // Paramètres de GET /appios/foods, dans l'ordre d'envoi. Les identifiants vont en minuscules.
    static func queryItems(_ search: FoodSearchQuery) -> [URLQueryItem] {
        var query: [URLQueryItem] = []
        if let text = search.text {
            query.append(URLQueryItem(name: "search", value: text))
        }
        query.append(URLQueryItem(name: "includeIncompatible", value: search.includeIncompatible ? "true" : "false"))
        // Absent vaut false pour l'API : on ne l'envoie que pour « Mes aliments ».
        if search.onlyCustom {
            query.append(URLQueryItem(name: "onlyCustom", value: "true"))
        }
        if let foodGroupID = search.foodGroupID {
            query.append(URLQueryItem(name: "foodGroupID", value: foodGroupID.uuidString.lowercased()))
        }
        if let language = search.language {
            query.append(URLQueryItem(name: "lang", value: language.rawValue))
        }
        query.append(URLQueryItem(name: "page", value: String(search.page)))
        query.append(URLQueryItem(name: "per", value: String(search.per)))
        return query
    }
}
