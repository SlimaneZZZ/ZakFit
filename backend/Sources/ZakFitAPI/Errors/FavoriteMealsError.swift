import Vapor

/// Erreurs des repas favoris (RG27)
enum FavoriteMealsError: Error {
    case notFound
    case invalidName
    case takenName
    case emptyUpdate
}

extension FavoriteMealsError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .notFound: .notFound
        case .takenName: .conflict
        case .invalidName, .emptyUpdate: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .notFound: "Favori introuvable."
        case .invalidName: "Le nom d'un favori doit compter de 1 à 80 caractères."
        case .takenName: "Tu as déjà un favori de ce nom."
        case .emptyUpdate: "Aucun champ à modifier."
        }
    }
}
