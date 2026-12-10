import Foundation

// Objectifs d'activité (UC21, RG37) et leur progression du jour.
// Pendant la visite : les objectifs d'exemple, et toute écriture refusée.
struct ActivityGoalService {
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

    // Objectifs en cours et clos ; l'écran garde ceux en cours.
    func fetchActivityGoals() async throws -> [ActivityGoal] {
        if await isGuest { return SampleData.current.activityGoals }
        let response: [ActivityGoalResponse] = try await apiClient.request(path: "/appios/activity-goals")
        return response.map(\.goal)
    }

    // 409 → .activityGoalAlreadyCurrent si un objectif en cours existe pour ce trio.
    func createActivityGoal(_ draft: ActivityGoalDraft) async throws -> ActivityGoal {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: ActivityGoalResponse = try await apiClient.request(
            path: "/appios/activity-goals",
            method: .post,
            body: CreateActivityGoalRequest(draft),
            conflictReason: .activityGoalAlreadyCurrent
        )
        return response.goal
    }

    // Nouvelle version de l'objectif, avec la nouvelle valeur.
    func updateActivityGoal(id: UUID, targetValue: Int) async throws -> ActivityGoal {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = UpdateActivityGoalRequest(targetValue: targetValue)
        let response: ActivityGoalResponse = try await apiClient.request(path: "/appios/activity-goals/\(id.uuidString.lowercased())", method: .patch, body: body)
        return response.goal
    }

    func deleteActivityGoal(id: UUID) async throws {
        guard await !isGuest else { throw AppError.actionDenied }
        try await apiClient.perform(path: "/appios/activity-goals/\(id.uuidString.lowercased())", method: .delete)
    }

    func fetchCategories() async throws -> [ActivityGoalCategory] {
        if await isGuest {
            return SampleCatalog.categories.map { ActivityGoalCategory(id: $0.id, code: $0.code, name: $0.name) }
        }
        let response: [GoalCategoryResponse] = try await apiClient.request(path: "/appios/activity-categories")
        return response.map(\.category)
    }

    // Progression des objectifs en cours, sur la période qui contient aujourd'hui.
    func fetchProgress() async throws -> [ActivityGoalProgress] {
        if await isGuest { return SampleData.current.activityGoalProgress }
        let response: DashboardGoalsResponse = try await apiClient.request(path: "/appios/dashboard")
        return response.progress
    }
}
