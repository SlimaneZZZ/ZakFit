import Vapor

/// Paramètres de l'export CSV mal formés (400)
enum ExportError: Error {
    case rangeRequired
    case invalidContent
}

extension ExportError: AbortError {
    var status: HTTPResponseStatus { .badRequest }

    var reason: String {
        switch self {
        case .rangeRequired: "L'export demande une plage : from et to."
        case .invalidContent: "Le paramètre content est obligatoire et vaut meals, activities ou all."
        }
    }
}
