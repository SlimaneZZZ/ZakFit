import Foundation

protocol FoodRepository: Sendable {
    // GET /appios/foods : aliments de base et personnels, hors archivés. Incompatibles masqués sauf demande (RG21).
    func searchFoods(_ query: FoodSearchQuery) async throws -> Page<FoodSummary>
    // GET /appios/foods/{id} : un aliment archivé reste lisible ; celui d'un autre répond 404 (RG09).
    func food(id: UUID) async throws -> FoodDetail
    // GET /appios/allergens : les 14 allergènes réglementaires (RG17).
    func allergens() async throws -> [Allergen]
    // GET /appios/food-groups : les groupes de CIQUAL, pour classer un aliment personnalisé (facultatif, RG19).
    func foodGroups() async throws -> [FoodGroup]
    // POST /appios/foods : aliment personnalisé (UC13). 400 si un contrôle échoue (RG18), avec la raison de l'API.
    func createFood(_ draft: CustomFoodDraft) async throws -> FoodDetail
    // DELETE /appios/foods/{id} : supprimé, ou archivé s'il sert déjà à un repas ou un favori (RG22).
    func deleteFood(id: UUID) async throws -> FoodDeletionOutcome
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

    func foodGroups() async throws -> [FoodGroup] {
        let response: [FoodGroupResponse] = try await client.send(.foodGroups())
        return response.map(\.group)
    }

    func createFood(_ draft: CustomFoodDraft) async throws -> FoodDetail {
        let response: FoodDetailResponse = try await client.send(.createFood(CreateCustomFoodRequest(draft)))
        return response.food
    }

    func deleteFood(id: UUID) async throws -> FoodDeletionOutcome {
        let response: DeletionOutcomeResponse = try await client.send(.deleteFood(id: id))
        return response.outcome
    }
}
