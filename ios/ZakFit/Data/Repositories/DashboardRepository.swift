import Foundation

// Tableau de bord d'un jour (UC23). Distinct de DayRepository (écran Repas)
// et de ActivityGoalRepository.fetchProgress (onglet Objectifs), qui restent tels quels.
protocol DashboardRepository: Sendable {
    // GET /appios/dashboard. Sans `date`, aujourd'hui dans le fuseau du profil. 400 pour un jour futur.
    func dashboard(on date: LocalDate?) async throws -> Dashboard
}

struct APIDashboardRepository: DashboardRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        let response: DashboardResponse = try await client.send(.dashboard(date: date))
        return response.dashboard
    }
}

// Par défaut d'un environnement assemblé sans tableau de bord (tests d'autres écrans) : toute lecture échoue.
struct UnavailableDashboardRepository: DashboardRepository {
    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        throw AppError.server
    }
}
