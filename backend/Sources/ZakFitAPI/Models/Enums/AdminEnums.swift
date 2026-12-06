import Foundation

// Listes de valeurs du journal d'administration (01-schema.sql, openapi.yaml). Les valeurs brutes sont celles de la base.

/// RG48 : action journalisée
enum AdminActionKind: String, Codable, Sendable {
    case block, suspend, reactivate
    case deleteUser = "delete_user"
    case create, update, archive, delete
}

/// RG48 : type de la cible d'une action
enum AdminTargetKind: String, Codable, Sendable {
    case user, food
    case activityType = "activity_type"
}
