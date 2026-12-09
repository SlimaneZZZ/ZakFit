import Foundation

// Historique (UC24, lot H). Le détail d'un jour réutilise `historyDay(_:)` (APIRequest.swift).
extension APIRequest {
    // Bornes incluses, 366 jours au plus ; une fin dans le futur est acceptée (jours vides).
    static func historySummary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) -> APIRequest {
        APIRequest(
            method: .get,
            path: "/appios/history",
            query: [
                URLQueryItem(name: "from", value: from.description),
                URLQueryItem(name: "to", value: to.description),
                URLQueryItem(name: "groupBy", value: groupBy.rawValue),
            ],
            access: .authenticated
        )
    }
}
