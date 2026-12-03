import Vapor

/// Paramètres de chemin ou de requête mal formés (400)
enum RequestError: Error {
    case invalidID(String)
    case invalidBoolean(String)
    case invalidNumber(String)
    case invalidDate(String)
    case invalidPage
    case invalidPer
    case invalidLang
    case invalidMealType
}

extension RequestError: AbortError {
    var status: HTTPResponseStatus { .badRequest }

    var reason: String {
        switch self {
        case .invalidID(let name): "L'identifiant \(name) doit être un UUID."
        case .invalidBoolean(let name): "Le paramètre \(name) vaut true ou false."
        case .invalidNumber(let name): "Le paramètre \(name) doit être un nombre positif ou nul."
        case .invalidDate(let name): "Le paramètre \(name) doit être une date au format AAAA-MM-JJ."
        case .invalidPage: "Le paramètre page doit être un entier de 1 à 1 000 000."
        case .invalidPer: "Le paramètre per doit être un entier de 1 à 100."
        case .invalidLang: "Le paramètre lang vaut fr ou en."
        case .invalidMealType: "Le paramètre mealType vaut breakfast, lunch, dinner ou snack."
        }
    }
}
