import Foundation

// Objectif calorique (UC20). Calculé (RG34) ou saisi de 1 200 à 6 000 kcal (RG35), macros par défaut.
// Pendant la visite : l'objectif d'exemple, et toute écriture refusée.
struct CalorieGoalService {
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

    // nil tant qu'aucun objectif n'est défini (404 de l'API).
    func fetchCalorieGoal() async throws -> CalorieGoal? {
        if await isGuest { return SampleData.current.calorieGoal }
        do {
            let response: CalorieGoalResponse = try await apiClient.request(path: "/appios/calorie-goal")
            return response.goal
        } catch AppError.notFound {
            return nil
        }
    }

    // 409 en mode calculé sans consentement, profil complet ou pesée.
    func saveComputedGoal() async throws -> CalorieGoal {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = SaveCalorieGoalRequest(mode: .computed, manualKcal: nil, macrosCustom: false)
        let response: CalorieGoalResponse = try await apiClient.request(path: "/appios/calorie-goal", method: .put, body: body, conflictReason: .computedGoalUnavailable)
        return response.goal
    }

    // 400 hors de 1 200 à 6 000 kcal.
    func saveManualGoal(kcal: Int) async throws -> CalorieGoal {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = SaveCalorieGoalRequest(mode: .manual, manualKcal: kcal, macrosCustom: false)
        let response: CalorieGoalResponse = try await apiClient.request(path: "/appios/calorie-goal", method: .put, body: body, conflictReason: .computedGoalUnavailable)
        return response.goal
    }
}
