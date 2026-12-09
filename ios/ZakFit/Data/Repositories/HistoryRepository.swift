import Foundation

protocol HistoryRepository: Sendable {
    // GET /appios/history?from=…&to=…&groupBy=… : une période par jour, semaine ou mois, et le total (UC24).
    func summary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) async throws -> HistorySummary
    // GET /appios/history/days/{date} : repas, séances, kcal brûlées, cible, pesée et énergie active du jour.
    // Jour futur : 400. L'écran ne le demande jamais.
    func day(_ date: LocalDate) async throws -> HistoryDay
}

struct APIHistoryRepository: HistoryRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func summary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) async throws -> HistorySummary {
        let response: HistorySummaryResponse = try await client.send(.historySummary(from: from, to: to, groupBy: groupBy))
        return response.summary
    }

    func day(_ date: LocalDate) async throws -> HistoryDay {
        let response: HistoryDayDetailResponse = try await client.send(.historyDay(date))
        return response.day
    }
}

// Valeur par défaut d'`AppEnvironment` pour un assemblage qui ne montre pas l'historique (tests d'autres écrans).
struct UnavailableHistoryRepository: HistoryRepository {
    func summary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) async throws -> HistorySummary {
        throw AppError.server
    }

    func day(_ date: LocalDate) async throws -> HistoryDay {
        throw AppError.server
    }
}
