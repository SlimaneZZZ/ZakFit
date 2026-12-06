import Vapor

/// Paramètres des statistiques du back-office mal formés (400)
enum StatsError: Error {
    case rangeRequired
    case invalidGranularity
}

extension StatsError: AbortError {
    var status: HTTPResponseStatus { .badRequest }

    var reason: String {
        switch self {
        case .rangeRequired: "Les statistiques demandent une plage : from et to."
        case .invalidGranularity: "Le paramètre granularity vaut day, week ou month."
        }
    }
}
