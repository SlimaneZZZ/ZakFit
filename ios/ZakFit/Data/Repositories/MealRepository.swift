import Foundation

protocol MealRepository: Sendable {
    // GET /appios/meals?date= : repas du jour, par type puis par création.
    func meals(on day: LocalDate) async throws -> [Meal]
    func meal(id: UUID) async throws -> Meal
    // POST /appios/meals. 400 si le jour est futur (RG23) ; 409 → AppError.conflict(reason: .archivedFood).
    func createMeal(_ draft: MealDraft, origin: MealOrigin) async throws -> Meal
    // PUT /appios/meals/{id} : la liste complète. Une ligne gardée porte son id (MealLine.input).
    func updateMeal(id: UUID, with draft: MealDraft) async throws -> Meal
    // DELETE /appios/meals/{id} : suppression réelle, la confirmation est faite par l'écran (US16).
    func deleteMeal(id: UUID) async throws
}

struct APIMealRepository: MealRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func meals(on day: LocalDate) async throws -> [Meal] {
        let response: MealDaysResponse = try await client.send(.meals(on: day))
        return response.days.flatMap(\.meals).map(\.meal)
    }

    func meal(id: UUID) async throws -> Meal {
        let response: MealResponse = try await client.send(.meal(id: id))
        return response.meal
    }

    func createMeal(_ draft: MealDraft, origin: MealOrigin) async throws -> Meal {
        let response: MealResponse = try await client.send(.createMeal(CreateMealRequest(draft, origin: origin)))
        return response.meal
    }

    func updateMeal(id: UUID, with draft: MealDraft) async throws -> Meal {
        let response: MealResponse = try await client.send(.updateMeal(id: id, UpdateMealRequest(draft)))
        return response.meal
    }

    func deleteMeal(id: UUID) async throws {
        _ = try await client.perform(.deleteMeal(id: id))
    }
}
