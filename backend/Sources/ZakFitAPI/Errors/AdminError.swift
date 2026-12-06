import Vapor

/// Erreurs du back-office : comptes, journal et paramètres des listes (RG06, RG07, RG44, RG45, RG48)
enum AdminError: Error {
    case userNotFound
    case cannotChangeOwnStatus
    case targetIsAdmin
    case statusUnchanged
    case blockedUntilInPast
    case blockedUntilWithoutBlock
    case invalidStatus
    case invalidRole
    case invalidUserSearch
    case invalidUserSort
    case invalidOrder
    case invalidActivitiesBound(String)
    case activitiesBoundsOrder
    case registeredRangeOrder
    case rangeOrder
    case invalidArchived
    case invalidAction
    case invalidTargetKind
}

extension AdminError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .userNotFound: .notFound
        case .cannotChangeOwnStatus, .targetIsAdmin, .statusUnchanged: .conflict
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .userNotFound: "Utilisateur introuvable."
        case .cannotChangeOwnStatus: "Un administrateur ne change pas son propre statut."
        case .targetIsAdmin: "Le compte d'un administrateur ne se bloque, ne se suspend ni ne se supprime depuis le back-office."
        case .statusUnchanged: "Le compte a déjà ce statut."
        case .blockedUntilInPast: "La fin du blocage (blockedUntil) doit être dans le futur."
        case .blockedUntilWithoutBlock: "blockedUntil ne s'envoie qu'avec le statut blocked."
        case .invalidStatus: "Le paramètre status vaut active, blocked ou suspended."
        case .invalidRole: "Le paramètre role vaut user ou admin."
        case .invalidUserSearch: "La recherche doit compter de 2 à 100 caractères."
        case .invalidUserSort: "Le paramètre sort vaut createdAt, lastName, email, status, activitiesCount ou lastLoginAt."
        case .invalidOrder: "Le paramètre order vaut asc ou desc."
        case .invalidActivitiesBound(let name): "Le paramètre \(name) doit être un entier positif ou nul."
        case .activitiesBoundsOrder: "minActivities ne peut pas dépasser maxActivities."
        case .registeredRangeOrder: "registeredTo ne peut pas précéder registeredFrom."
        case .rangeOrder: "La fin de la plage (to) ne peut pas précéder son début (from)."
        case .invalidArchived: "Le paramètre archived vaut false, true ou all."
        case .invalidAction: "Le paramètre action vaut block, suspend, reactivate, delete_user, create, update, archive ou delete."
        case .invalidTargetKind: "Le paramètre targetKind vaut user, food ou activity_type."
        }
    }
}
