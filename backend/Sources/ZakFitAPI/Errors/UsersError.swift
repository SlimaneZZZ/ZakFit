import Vapor

enum UsersError: Error {
    case invalidCredentials
    case takenEmail
    case invalidEmail
    case invalidName(field: String)
    case weakPassword
    case passwordTooLong
    case passwordMismatch
    case wrongPassword
    case adultDeclarationRequired
    case invalidTimeZone
    case emptyUpdate
    case adminCannotDeleteSelf
    case hasAdminActions
}

extension UsersError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .invalidCredentials: .unauthorized
        case .takenEmail, .adminCannotDeleteSelf, .hasAdminActions: .conflict
        case .invalidEmail, .invalidName, .weakPassword, .passwordTooLong, .passwordMismatch, .wrongPassword,
             .adultDeclarationRequired, .invalidTimeZone, .emptyUpdate: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .invalidCredentials: "Email ou mot de passe incorrect."
        case .takenEmail: "Cet email est déjà utilisé."
        case .invalidEmail: "L'email n'a pas un format valide."
        case .invalidName(let field): "Le champ \(field) doit compter de 1 à 50 caractères."
        case .weakPassword: "Le mot de passe doit compter au moins 8 caractères, dont une lettre et un chiffre."
        case .passwordTooLong: "Le mot de passe ne doit pas dépasser 72 octets (une lettre accentuée compte pour 2)."
        case .passwordMismatch: "La confirmation ne correspond pas au mot de passe."
        case .wrongPassword: "Le mot de passe est incorrect."
        case .adultDeclarationRequired: "ZakFit est réservé aux personnes de 18 ans ou plus."
        case .invalidTimeZone: "Le fuseau horaire est inconnu."
        case .emptyUpdate: "Aucun champ à modifier."
        case .adminCannotDeleteSelf: "Un administrateur ne peut pas supprimer son propre compte."
        case .hasAdminActions: "Ce compte a des actions d'administration journalisées : il peut être suspendu, pas supprimé."
        }
    }
}
