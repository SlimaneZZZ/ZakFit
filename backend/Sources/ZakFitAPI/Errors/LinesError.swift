import Vapor

/// Erreurs d'une ligne de repas ou de favori (RG19, RG20, RG22, RG24)
enum LinesError: Error {
    case invalidCount(owner: String)
    case quantityMode
    case quantityOutOfRange
    case invalidPortionCount
    case archivedFood(String)
}

extension LinesError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .archivedFood: .conflict
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .invalidCount(let owner): "Un \(owner) compte de 1 à 50 lignes."
        case .quantityMode: "Une ligne donne soit quantityG, soit foodPortionID et portionCount."
        case .quantityOutOfRange: "La quantité d'une ligne doit être comprise entre 1 et 5 000 g."
        case .invalidPortionCount: "Le nombre d'unités d'une ligne doit être supérieur à 0 et d'au plus 9 999,99."
        case .archivedFood(let name): "L'aliment « \(name) » est archivé : il ne s'ajoute plus à un repas ni à un favori."
        }
    }
}
