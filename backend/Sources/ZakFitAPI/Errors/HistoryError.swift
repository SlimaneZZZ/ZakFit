import Vapor

/// Erreurs du tableau de bord et de l'historique (400)
enum HistoryError: Error {
    case futureDay
    case rangeRequired
    case invalidGroupBy
}

extension HistoryError: AbortError {
    var status: HTTPResponseStatus { .badRequest }

    var reason: String {
        switch self {
        case .futureDay: "Le jour demandé ne peut pas être dans le futur."
        case .rangeRequired: "L'historique demande une plage : from et to."
        case .invalidGroupBy: "Le paramètre groupBy est obligatoire et vaut day, week ou month."
        }
    }
}
