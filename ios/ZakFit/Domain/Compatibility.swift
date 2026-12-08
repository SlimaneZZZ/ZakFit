// Compatibilité d'un aliment avec le profil de santé de l'utilisateur, calculée par l'API (RG21).
// Sans consentement ni profil de santé, l'API ne calcule aucun conflit : `incompatible` n'arrive jamais.
struct Compatibility: Equatable, Sendable {
    let status: CompatibilityStatus
    let conflicts: [CompatibilityConflict]
    let notices: [CompatibilityNotice]
}

enum CompatibilityStatus: String, Codable, Sendable {
    case compatible
    case incompatible
    // Étiquettes non vérifiées : l'absence d'étiquette ne vaut jamais « compatible » (RG21).
    case unverified
}

struct CompatibilityConflict: Equatable, Hashable, Sendable {
    let kind: ConflictKind
    // Code de l'allergène (`arachides`, `lait`…), `vegetarian`, `vegan`, ou la préférence de viande (`no_pork`…).
    let code: String
}

enum ConflictKind: String, Codable, Sendable {
    case allergen
    case vegetarian
    case vegan
    case pork
}

enum CompatibilityNotice: String, Codable, Sendable {
    case certificationUnknown = "certification_unknown"
    case labelsNotVerified = "labels_not_verified"
    case containsAlcohol = "contains_alcohol"
}
