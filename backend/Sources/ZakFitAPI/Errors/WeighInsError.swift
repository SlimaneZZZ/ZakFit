import Vapor

/// Erreurs des pesées et de l'énergie active (RG13, RG33, RG39, RG40)
enum WeighInsError: Error {
    case notFound
    case invalidWeight
    case futureDay
    case dayTaken
    case healthUUIDTaken
    case invalidImportSize
    case invalidEnergyImportSize
}

extension WeighInsError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .notFound: .notFound
        case .dayTaken, .healthUUIDTaken: .conflict
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .notFound: "Pesée introuvable."
        case .invalidWeight: "Le poids doit être compris entre 30 et 300 kg."
        case .futureDay: "Le jour d'une pesée ne peut pas être dans le futur."
        case .dayTaken: "Une pesée existe déjà ce jour-là : confirme son remplacement (replaceExisting)."
        case .healthUUIDTaken: "Cet identifiant Santé est déjà enregistré sur une autre pesée."
        case .invalidImportSize: "Un import compte de 1 à 500 pesées."
        case .invalidEnergyImportSize: "Un import compte de 1 à 400 jours."
        }
    }
}
