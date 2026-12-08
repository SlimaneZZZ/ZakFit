import Foundation

// Objectif calorique (UC20). Calculé (RG34) ou saisi de 1 200 à 6 000 kcal (RG35), macros par défaut.
protocol CalorieGoalRepository: Sendable {
    // nil tant qu'aucun objectif n'est défini (404 de l'API).
    func fetchCalorieGoal() async throws -> CalorieGoal?
    // 409 en mode calculé sans consentement, profil complet ou pesée.
    func saveComputedGoal() async throws -> CalorieGoal
    // 400 hors de 1 200 à 6 000 kcal.
    func saveManualGoal(kcal: Int) async throws -> CalorieGoal
}

struct APICalorieGoalRepository: CalorieGoalRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func fetchCalorieGoal() async throws -> CalorieGoal? {
        do {
            let response: CalorieGoalResponse = try await client.send(.calorieGoal())
            return response.goal
        } catch AppError.notFound {
            return nil
        }
    }

    func saveComputedGoal() async throws -> CalorieGoal {
        let body = SaveCalorieGoalRequest(mode: .computed, manualKcal: nil, macrosCustom: false)
        let response: CalorieGoalResponse = try await client.send(.saveCalorieGoal(body))
        return response.goal
    }

    func saveManualGoal(kcal: Int) async throws -> CalorieGoal {
        let body = SaveCalorieGoalRequest(mode: .manual, manualKcal: kcal, macrosCustom: false)
        let response: CalorieGoalResponse = try await client.send(.saveCalorieGoal(body))
        return response.goal
    }
}
