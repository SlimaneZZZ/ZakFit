import Foundation

// Tableau de bord d'un jour (UC23). Pendant la visite : calculé sur les données d'exemple.
struct DashboardService {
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

    // GET /appios/dashboard. Sans `date`, aujourd'hui dans le fuseau du profil. 400 pour un jour futur.
    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        if await isGuest { return try SampleData.current.dashboard(on: date) }
        let response: DashboardResponse = try await apiClient.request(path: "/appios/dashboard", query: date.map { [URLQueryItem(name: "date", value: $0.description)] } ?? [])
        return response.dashboard
    }
}
