import Foundation

enum UserRole: String, Codable, Sendable {
    case user
    case admin
}

enum AccountStatus: String, Codable, Sendable {
    case active
    case blocked
    case suspended
}

// Profil de la session, tenu en mémoire seulement : l'app ne garde que le jeton (06-architecture §3.3).
struct UserProfile: Equatable, Sendable, Identifiable {
    let id: UUID
    let firstName: String
    let lastName: String
    let email: String
    let role: UserRole
    let status: AccountStatus
    let timeZone: String
    // Les deux drapeaux qui décident de l'écran d'arrivée (consentement ou onglets).
    let healthConsentActive: Bool
    let calorieGoalDefined: Bool
}

extension UserProfile {
    // Compte fictif pour les tests et les aperçus.
    static let sample = UserProfile(
        id: UUID(uuidString: "3F2B8C1E-7A4D-4E9B-9C21-5D6E8F0A1B2C")!,
        firstName: "Zak",
        lastName: "LeBoss",
        email: "zak.leboss@example.com",
        role: .user,
        status: .active,
        timeZone: "Europe/Paris",
        healthConsentActive: false,
        calorieGoalDefined: false
    )
}
