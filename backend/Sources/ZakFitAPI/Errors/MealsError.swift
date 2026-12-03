import Vapor

/// Erreurs des repas (RG23 à RG28)
enum MealsError: Error {
    case notFound
    case futureDay
    case dateWithRange
    case incompleteRange
    case rangeOrder
    case rangeTooLong
    case kcalFilterOrder
    case estimatedOnlyForPhoto
    case invalidEstimated
    case lineNotFound
    case duplicateLine
    case lineFoodChanged
}

extension MealsError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .notFound, .lineNotFound: .notFound
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .notFound: "Repas introuvable."
        case .futureDay: "Le jour d'un repas ne peut pas être dans le futur."
        case .dateWithRange: "Donner soit date, soit from et to, pas les deux."
        case .incompleteRange: "Une plage demande from et to."
        case .rangeOrder: "La fin de la plage (to) ne peut pas précéder son début (from)."
        case .rangeTooLong: "Une plage compte 366 jours au plus."
        case .kcalFilterOrder: "minKcal ne peut pas dépasser maxKcal."
        case .estimatedOnlyForPhoto: "Les grammes estimés (estimatedG) ne s'envoient que pour un repas issu d'une photo."
        case .invalidEstimated: "Les grammes estimés doivent être compris entre 0 et 5 000 g."
        case .lineNotFound: "Ligne de repas introuvable."
        case .duplicateLine: "Une ligne est présente deux fois dans la liste."
        case .lineFoodChanged: "Une ligne existante ne change pas d'aliment : retire-la et ajoutes-en une nouvelle."
        }
    }
}
