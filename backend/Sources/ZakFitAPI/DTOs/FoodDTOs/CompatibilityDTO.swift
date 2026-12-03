import Foundation
import Vapor

/// Étiquette de compatibilité d'un aliment pour l'utilisateur connecté (RG21)
struct CompatibilityDTO: Content, Equatable {
    let status: CompatibilityStatus
    let conflicts: [CompatibilityConflictDTO]
    let notices: [CompatibilityNotice]
}

struct CompatibilityConflictDTO: Content, Equatable {
    let kind: ConflictKind
    /// Code de l'allergène, ou rappel du régime contredit
    let code: String
}

enum CompatibilityStatus: String, Codable, Sendable {
    case compatible, incompatible, unverified
}

enum ConflictKind: String, Codable, Sendable {
    case allergen, vegetarian, vegan, pork
}

enum CompatibilityNotice: String, Codable, Sendable {
    case certificationUnknown = "certification_unknown"
    case labelsNotVerified = "labels_not_verified"
    case containsAlcohol = "contains_alcohol"
}
