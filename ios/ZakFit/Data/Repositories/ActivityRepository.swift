import Foundation

// Séances de l'utilisateur et référentiel des types et catégories (UC08 à UC11).
protocol ActivityRepository: Sendable {
    // GET /appios/activity-categories : catégories et types non archivés (RG29).
    func categories() async throws -> [ActivityCategory]
    // GET /appios/activities : une page, filtres et tri de RG32. Les séances ignorées n'y sont jamais.
    func activities(_ query: ActivityQuery) async throws -> Page<Activity>
    // POST /appios/activities/estimate : rien n'est enregistré.
    func estimate(typeID: UUID, durationMin: Int) async throws -> ActivityEstimate
    // POST /appios/activities. 400 si la durée, la date ou les kcal sortent des bornes (RG30, RG31).
    func createActivity(_ draft: ActivityDraft) async throws -> Activity
    // PATCH /appios/activities/{id} : seuls les champs changés.
    func updateActivity(id: UUID, _ changes: ActivityChanges) async throws -> Activity
    // PATCH /appios/activities/{id} avec `healthUUID` : la séance a été écrite dans Santé par ZakFit (RG33).
    func linkHealthWorkout(activityID: UUID, healthUUID: UUID) async throws -> Activity
    // DELETE /appios/activities/{id} : supprimée, ou ignorée si elle vient de Santé (RG33).
    func deleteActivity(id: UUID) async throws
}

struct APIActivityRepository: ActivityRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func categories() async throws -> [ActivityCategory] {
        let response: [ActivityCategoryResponse] = try await client.send(.activityCategories())
        return response.map(\.category)
    }

    func activities(_ query: ActivityQuery) async throws -> Page<Activity> {
        let response: ActivityPageResponse = try await client.send(.activities(query))
        return response.page
    }

    func estimate(typeID: UUID, durationMin: Int) async throws -> ActivityEstimate {
        let body = EstimateActivityRequest(activityTypeID: typeID, durationMin: durationMin)
        let response: ActivityEstimateResponse = try await client.send(.estimateActivity(body))
        return response.estimate
    }

    func createActivity(_ draft: ActivityDraft) async throws -> Activity {
        let response: ActivityResponse = try await client.send(.createActivity(CreateActivityRequest(draft)))
        return response.activity
    }

    func updateActivity(id: UUID, _ changes: ActivityChanges) async throws -> Activity {
        let response: ActivityResponse = try await client.send(.updateActivity(id: id, UpdateActivityRequest(changes: changes)))
        return response.activity
    }

    func linkHealthWorkout(activityID: UUID, healthUUID: UUID) async throws -> Activity {
        let body = LinkActivityHealthRequest(healthUUID: healthUUID)
        let response: ActivityResponse = try await client.send(.linkActivityHealth(id: activityID, body))
        return response.activity
    }

    func deleteActivity(id: UUID) async throws {
        _ = try await client.perform(.deleteActivity(id: id))
    }
}
