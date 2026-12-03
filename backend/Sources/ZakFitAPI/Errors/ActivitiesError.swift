import Vapor

/// Erreurs des séances et de leurs imports (RG29 à RG33)
enum ActivitiesError: Error {
    case notFound
    case typeNotFound
    case typeArchived
    case invalidDuration
    case futureStart
    case invalidKcal
    case emptyUpdate
    case nullField(String)
    case healthUUIDTaken
    case importedHealthUUIDLocked
    case invalidImportSize
    case invalidSort
    case invalidMinDuration
    case rangeOrder
}

extension ActivitiesError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .notFound, .typeNotFound: .notFound
        case .typeArchived, .healthUUIDTaken: .conflict
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .notFound: "Séance introuvable."
        case .typeNotFound: "Type d'activité introuvable."
        case .typeArchived: "Ce type d'activité est archivé : choisis-en un autre."
        case .invalidDuration: "La durée doit être un nombre entier de 1 à 600 minutes."
        case .futureStart: "Le début d'une séance ne peut pas être dans le futur."
        case .invalidKcal: "Les calories doivent être comprises entre 0 et 5 000."
        case .emptyUpdate: "Aucun champ à modifier."
        case .nullField(let name): "Le champ \(name) ne peut pas être vide."
        case .healthUUIDTaken: "Cet identifiant Santé est déjà enregistré sur une autre séance."
        case .importedHealthUUIDLocked: "Une séance importée de Santé garde son identifiant Santé."
        case .invalidImportSize: "Un import compte de 1 à 500 séances."
        case .invalidSort: "Le paramètre sort vaut date_desc, date_asc, type ou duration."
        case .invalidMinDuration: "Le paramètre minDuration doit être un entier de 1 à 600."
        case .rangeOrder: "La fin de la plage (to) ne peut pas précéder son début (from)."
        }
    }
}
