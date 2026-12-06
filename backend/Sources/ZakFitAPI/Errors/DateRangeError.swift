import Vapor

/// Plage de jours `from` et `to` mal formée (400)
enum DateRangeError: Error {
    case order
    case tooLong
}

extension DateRangeError: AbortError {
    var status: HTTPResponseStatus { .badRequest }

    var reason: String {
        switch self {
        case .order: "La fin de la plage (to) ne peut pas précéder son début (from)."
        case .tooLong: "Une plage compte 366 jours au plus."
        }
    }
}
