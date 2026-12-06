import Vapor

/// Erreurs des objectifs d'activité (RG37)
enum ActivityGoalsError: Error {
    case notFound
    case categoryNotFound
    case invalidTarget
    case sessionNeedsKcal
    case alreadyCurrent
    case alreadyClosed
}

extension ActivityGoalsError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .notFound, .categoryNotFound: .notFound
        case .alreadyCurrent, .alreadyClosed: .conflict
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .notFound: "Objectif d'activité introuvable."
        case .categoryNotFound: "Catégorie d'activité introuvable."
        case .invalidTarget: "La valeur de l'objectif doit être un entier strictement positif."
        case .sessionNeedsKcal: "Un objectif par séance porte sur les calories (metric kcal)."
        case .alreadyCurrent: "Un objectif en cours existe déjà pour cette métrique, cette période et cette catégorie."
        case .alreadyClosed: "Cet objectif est déjà clos."
        }
    }
}
