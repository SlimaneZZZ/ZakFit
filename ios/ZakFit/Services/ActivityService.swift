import Foundation

// Séances de l'utilisateur et référentiel des types et catégories (UC08 à UC11).
// Pendant la visite : les séances d'exemple, et toute écriture refusée.
struct ActivityService {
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

    // GET /appios/activity-categories : catégories et types non archivés (RG29).
    func categories() async throws -> [ActivityCategory] {
        if await isGuest { return SampleCatalog.categories }
        let response: [ActivityCategoryResponse] = try await apiClient.request(path: "/appios/activity-categories")
        return response.map(\.category)
    }

    // GET /appios/activities : une page, filtres et tri de RG32. Les séances ignorées n'y sont jamais.
    func activities(_ query: ActivityQuery) async throws -> Page<Activity> {
        if await isGuest { return SampleData.current.activityPage(query) }
        let response: ActivityPageResponse = try await apiClient.request(path: "/appios/activities", query: Self.queryItems(query))
        return response.page
    }

    // POST /appios/activities/estimate : rien n'est enregistré.
    func estimate(typeID: UUID, durationMin: Int) async throws -> ActivityEstimate {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = EstimateActivityRequest(activityTypeID: typeID, durationMin: durationMin)
        let response: ActivityEstimateResponse = try await apiClient.request(path: "/appios/activities/estimate", method: .post, body: body)
        return response.estimate
    }

    // POST /appios/activities. 400 si la durée, la date ou les kcal sortent des bornes (RG30, RG31).
    func createActivity(_ draft: ActivityDraft) async throws -> Activity {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: ActivityResponse = try await apiClient.request(
            path: "/appios/activities",
            method: .post,
            body: CreateActivityRequest(draft),
            conflictReason: .archivedActivityType
        )
        return response.activity
    }

    // PATCH /appios/activities/{id} : seuls les champs changés.
    func updateActivity(id: UUID, _ changes: ActivityChanges) async throws -> Activity {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: ActivityResponse = try await apiClient.request(
            path: "/appios/activities/\(id.uuidString.lowercased())",
            method: .patch,
            body: UpdateActivityRequest(changes: changes),
            conflictReason: .archivedActivityType
        )
        return response.activity
    }

    // PATCH /appios/activities/{id} avec `healthUUID` : la séance a été écrite dans Santé par ZakFit (RG33).
    func linkHealthWorkout(activityID: UUID, healthUUID: UUID) async throws -> Activity {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = LinkActivityHealthRequest(healthUUID: healthUUID)
        let response: ActivityResponse = try await apiClient.request(path: "/appios/activities/\(activityID.uuidString.lowercased())", method: .patch, body: body)
        return response.activity
    }

    // DELETE /appios/activities/{id} : supprimée, ou ignorée si elle vient de Santé (RG33).
    func deleteActivity(id: UUID) async throws {
        guard await !isGuest else { throw AppError.actionDenied }
        try await apiClient.perform(path: "/appios/activities/\(id.uuidString.lowercased())", method: .delete)
    }

    // Filtres combinables et tri par liste blanche (RG32). Seuls les filtres choisis sont envoyés.
    static func queryItems(_ query: ActivityQuery) -> [URLQueryItem] {
        var items: [URLQueryItem] = []
        if let categoryID = query.categoryID {
            items.append(URLQueryItem(name: "activityCategoryID", value: categoryID.uuidString.lowercased()))
        }
        if let minDuration = query.minDuration {
            items.append(URLQueryItem(name: "minDuration", value: String(minDuration)))
        }
        if let from = query.from {
            items.append(URLQueryItem(name: "from", value: from.description))
        }
        if let to = query.to {
            items.append(URLQueryItem(name: "to", value: to.description))
        }
        items.append(URLQueryItem(name: "sort", value: query.sort.rawValue))
        if let language = query.language {
            items.append(URLQueryItem(name: "lang", value: language.rawValue))
        }
        items.append(URLQueryItem(name: "page", value: String(query.page)))
        items.append(URLQueryItem(name: "per", value: String(query.per)))
        return items
    }
}
