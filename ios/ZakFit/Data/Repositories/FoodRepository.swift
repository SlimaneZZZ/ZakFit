import Foundation

protocol FoodRepository: Sendable {
    // GET /appios/foods : aliments de base et personnels, hors archivés. Incompatibles masqués sauf demande (RG21).
    func searchFoods(_ query: FoodSearchQuery) async throws -> Page<FoodSummary>
    // GET /appios/foods/{id} : un aliment archivé reste lisible ; celui d'un autre répond 404 (RG09).
    func food(id: UUID) async throws -> FoodDetail
    // GET /appios/allergens : les 14 allergènes réglementaires (RG17).
    func allergens() async throws -> [Allergen]
}

struct APIFoodRepository: FoodRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func searchFoods(_ query: FoodSearchQuery) async throws -> Page<FoodSummary> {
        let response: PageResponse<FoodSummaryResponse> = try await client.send(.searchFoods(query))
        return response.page(\.food)
    }

    func food(id: UUID) async throws -> FoodDetail {
        let response: FoodDetailResponse = try await client.send(.food(id: id))
        return response.food
    }

    func allergens() async throws -> [Allergen] {
        let response: [AllergenResponse] = try await client.send(.allergens())
        return response.map(\.allergen)
    }
}
