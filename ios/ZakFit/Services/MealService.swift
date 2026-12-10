import Foundation

// Repas et journée de l'écran Repas. Pendant la visite : les repas d'exemple, et toute écriture refusée.
struct MealService {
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

    // GET /appios/history/days/{date} : repas, total consommé et cible du jour (RG52) en un appel.
    // Jour futur : 400 → AppError.validation. L'écran ne le demande jamais.
    func day(_ date: LocalDate) async throws -> MealDay {
        if await isGuest {
            let sample = SampleData.current
            guard date <= sample.today else { throw AppError.validation(reason: SampleData.futureDayReason) }
            return sample.mealDay(on: date)
        }
        let response: HistoryDayResponse = try await apiClient.request(path: "/appios/history/days/\(date.description)")
        return response.day
    }

    // GET /appios/meals?date= : repas du jour, par type puis par création.
    func meals(on day: LocalDate) async throws -> [Meal] {
        if await isGuest { return SampleData.current.meals(on: day) }
        let response: MealDaysResponse = try await apiClient.request(path: "/appios/meals", query: [URLQueryItem(name: "date", value: day.description)])
        return response.days.flatMap(\.meals).map(\.meal)
    }

    func meal(id: UUID) async throws -> Meal {
        if await isGuest {
            guard let meal = SampleData.current.meal(id: id) else { throw AppError.notFound }
            return meal
        }
        let response: MealResponse = try await apiClient.request(path: "/appios/meals/\(id.uuidString.lowercased())")
        return response.meal
    }

    // POST /appios/meals. 400 si le jour est futur (RG23) ; 409 → AppError.conflict(reason: .archivedFood).
    func createMeal(_ draft: MealDraft, origin: MealOrigin) async throws -> Meal {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: MealResponse = try await apiClient.request(
            path: "/appios/meals",
            method: .post,
            body: CreateMealRequest(draft, origin: origin),
            conflictReason: .archivedFood
        )
        return response.meal
    }

    // PUT /appios/meals/{id} : la liste complète. Une ligne gardée porte son id (MealLine.input).
    func updateMeal(id: UUID, with draft: MealDraft) async throws -> Meal {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: MealResponse = try await apiClient.request(
            path: "/appios/meals/\(id.uuidString.lowercased())",
            method: .put,
            body: UpdateMealRequest(draft),
            conflictReason: .archivedFood
        )
        return response.meal
    }

    // DELETE /appios/meals/{id} : suppression réelle, la confirmation est faite par l'écran (US16).
    func deleteMeal(id: UUID) async throws {
        guard await !isGuest else { throw AppError.actionDenied }
        try await apiClient.perform(path: "/appios/meals/\(id.uuidString.lowercased())", method: .delete)
    }
}
