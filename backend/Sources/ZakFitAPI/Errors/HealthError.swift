import Vapor

/// Erreurs du consentement santé et du profil de santé
enum HealthError: Error {
    case consentRequired
    case consentAlreadyActive
    case noActiveConsent
    case consentNotAccepted
    case invalidTextVersion
    case invalidBirthYear
    case underage
    case invalidHeight
    case veganRequiresVegetarian
    case vegetarianWithMeatPreference
    case duplicateAllergen
    case tooManyAllergens
    case unknownAllergen
    case emptyUpdate
}

extension HealthError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .consentRequired, .consentAlreadyActive, .noActiveConsent: .conflict
        case .unknownAllergen: .notFound
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .consentRequired: "Cette action demande un consentement santé actif."
        case .consentAlreadyActive: "Un consentement santé est déjà actif."
        case .noActiveConsent: "Aucun consentement santé actif à retirer."
        case .consentNotAccepted: "Le consentement doit être accepté explicitement."
        case .invalidTextVersion: "La version du texte doit compter de 1 à 20 caractères."
        case .invalidBirthYear: "L'année de naissance doit être 1900 ou plus."
        case .underage: "L'année de naissance doit donner 18 ans ou plus cette année."
        case .invalidHeight: "La taille doit être comprise entre 100 et 250 cm."
        case .veganRequiresVegetarian: "Un régime végan est aussi végétarien."
        case .vegetarianWithMeatPreference: "Un régime végétarien n'a pas de préférence de viande."
        case .duplicateAllergen: "Un allergène est présent deux fois dans la liste."
        case .tooManyAllergens: "La liste compte au plus 14 allergènes."
        case .unknownAllergen: "Allergène introuvable."
        case .emptyUpdate: "Aucun champ à modifier."
        }
    }
}
