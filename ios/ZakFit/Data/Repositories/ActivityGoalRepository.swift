import Foundation

// Objectifs d'activité (UC21, RG37) et leur progression du jour.
protocol ActivityGoalRepository: Sendable {
    // Objectifs en cours et clos ; l'écran garde ceux en cours.
    func fetchActivityGoals() async throws -> [ActivityGoal]
    // 409 → .activityGoalAlreadyCurrent si un objectif en cours existe pour ce trio.
    func createActivityGoal(_ draft: ActivityGoalDraft) async throws -> ActivityGoal
    // Nouvelle version de l'objectif, avec la nouvelle valeur.
    func updateActivityGoal(id: UUID, targetValue: Int) async throws -> ActivityGoal
    func deleteActivityGoal(id: UUID) async throws
    func fetchCategories() async throws -> [ActivityGoalCategory]
    // Progression des objectifs en cours, sur la période qui contient aujourd'hui.
    func fetchProgress() async throws -> [ActivityGoalProgress]
}

struct APIActivityGoalRepository: ActivityGoalRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func fetchActivityGoals() async throws -> [ActivityGoal] {
        let response: [ActivityGoalResponse] = try await client.send(.activityGoals())
        return response.map(\.goal)
    }

    func createActivityGoal(_ draft: ActivityGoalDraft) async throws -> ActivityGoal {
        let response: ActivityGoalResponse = try await client.send(.createActivityGoal(CreateActivityGoalRequest(draft)))
        return response.goal
    }

    func updateActivityGoal(id: UUID, targetValue: Int) async throws -> ActivityGoal {
        let body = UpdateActivityGoalRequest(targetValue: targetValue)
        let response: ActivityGoalResponse = try await client.send(.updateActivityGoal(id: id, body))
        return response.goal
    }

    func deleteActivityGoal(id: UUID) async throws {
        _ = try await client.perform(.deleteActivityGoal(id: id))
    }

    func fetchCategories() async throws -> [ActivityGoalCategory] {
        let response: [GoalCategoryResponse] = try await client.send(.activityGoalCategories())
        return response.map(\.category)
    }

    func fetchProgress() async throws -> [ActivityGoalProgress] {
        let response: DashboardGoalsResponse = try await client.send(.dashboardGoals())
        return response.progress
    }
}
