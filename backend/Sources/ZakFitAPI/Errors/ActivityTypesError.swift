import Vapor

/// Erreurs des types d'activité du back-office (RG29, RG46)
enum ActivityTypesError: Error {
    case notFound
    case invalidCode
    case codeTaken
    case invalidName(String)
    case invalidMet
    case invalidInstructions(String)
    case categoryNotFound
    case muscleGroupNotFound
    case duplicateMuscleGroup
    case immutableField(String)
    case emptyUpdate
    case nullField(String)
    case invalidSearch
}

extension ActivityTypesError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .notFound, .categoryNotFound, .muscleGroupNotFound: .notFound
        case .codeTaken: .conflict
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .notFound: "Type d'activité introuvable."
        case .invalidCode: "Le code du Compendium compte exactement 5 chiffres."
        case .codeTaken: "Ce code du Compendium est déjà utilisé par un autre type d'activité."
        case .invalidName(let field): "Le champ \(field) doit compter de 1 à 80 caractères."
        case .invalidMet: "Le MET du Compendium vaut de 1 à 999,9, avec une décimale au plus : il est recopié tel quel."
        case .invalidInstructions(let field): "Le champ \(field) compte 2 000 caractères au plus."
        case .categoryNotFound: "Catégorie d'activité introuvable."
        case .muscleGroupNotFound: "Groupe musculaire introuvable."
        case .duplicateMuscleGroup: "Un groupe musculaire est présent deux fois dans la liste."
        case .immutableField(let field): "Le champ \(field) ne se modifie jamais (conditions d'usage du Compendium)."
        case .emptyUpdate: "Aucun champ à modifier."
        case .nullField(let field): "Le champ \(field) ne peut pas être vide."
        case .invalidSearch: "La recherche doit compter de 2 à 80 caractères."
        }
    }
}
