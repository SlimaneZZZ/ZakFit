import Foundation

// Historique (UC24). Pendant la visite : calculé sur les données d'exemple.
struct HistoryService {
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

    // GET /appios/history?from=…&to=…&groupBy=… : une période par jour, semaine ou mois, et le total.
    func summary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) async throws -> HistorySummary {
        if await isGuest { return try SampleData.current.historySummary(from: from, to: to, groupBy: groupBy) }
        let response: HistorySummaryResponse = try await apiClient.request(path: "/appios/history", query: [
            URLQueryItem(name: "from", value: from.description),
            URLQueryItem(name: "to", value: to.description),
            URLQueryItem(name: "groupBy", value: groupBy.rawValue),
        ])
        return response.summary
    }

    // GET /appios/export?from=…&to=…&content=…&lang=… : le fichier CSV de la période (UC27, US25), tel quel.
    // Pas d'export pendant la visite : l'écran demande d'abord un compte.
    func exportCSV(from: LocalDate, to: LocalDate, content: ExportContent, lang: String) async throws -> Data {
        try await apiClient.perform(path: "/appios/export", query: [
            URLQueryItem(name: "from", value: from.description),
            URLQueryItem(name: "to", value: to.description),
            URLQueryItem(name: "content", value: content.rawValue),
            URLQueryItem(name: "lang", value: lang),
        ])
    }

    // GET /appios/history/days/{date} : repas, séances, kcal brûlées, cible, pesée et énergie active du jour.
    // Jour futur : 400. L'écran ne le demande jamais.
    func day(_ date: LocalDate) async throws -> HistoryDay {
        if await isGuest { return try SampleData.current.historyDay(date) }
        let response: HistoryDayDetailResponse = try await apiClient.request(path: "/appios/history/days/\(date.description)")
        return response.day
    }
}
