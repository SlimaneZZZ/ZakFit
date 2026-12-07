import Foundation

// Réponse de GET /appios/profile, de l'inscription et de la connexion (champ `user`).
struct ProfileResponse: Decodable, Sendable {
    let id: UUID
    let lastName: String
    let firstName: String
    let email: String
    let role: UserRole
    let status: AccountStatus
    let timeZone: String
    let adultDeclaredAt: Date
    let healthConsentActive: Bool
    let calorieGoalDefined: Bool
    let createdAt: Date
    let updatedAt: Date

    var profile: UserProfile {
        UserProfile(
            id: id,
            firstName: firstName,
            lastName: lastName,
            email: email,
            role: role,
            status: status,
            timeZone: timeZone,
            healthConsentActive: healthConsentActive,
            calorieGoalDefined: calorieGoalDefined
        )
    }
}
