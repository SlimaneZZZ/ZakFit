import Fluent
import Foundation
import SQLKit
import Vapor

/// Compte de l'utilisateur, sans le hash du mot de passe (RG03)
struct ProfileResponseDTO: Content {
    let id: UUID
    let lastName: String
    let firstName: String
    let email: String
    let role: UserRole
    let status: UserStatus
    let timeZone: String
    let adultDeclaredAt: Date
    let healthConsentActive: Bool
    let calorieGoalDefined: Bool
    let createdAt: Date
    let updatedAt: Date

    /// `healthConsentActive` et `calorieGoalDefined` permettent à l'app de reprendre le questionnaire (UC03)
    static func make(for user: User, on db: any Database) async throws -> ProfileResponseDTO {
        let userID = try user.requireID()
        let consent = try await HealthConsent.query(on: db)
            .filter(\.$userID == userID)
            .filter(\.$withdrawnAt == nil)
            .count()
        let goals = try await (db as! any SQLDatabase)
            .raw("SELECT COUNT(*) AS n FROM calorie_goal WHERE id_user = \(bind: userID)")
            .first()?.decode(column: "n", as: Int.self) ?? 0
        return ProfileResponseDTO(
            id: userID, lastName: user.lastName, firstName: user.firstName, email: user.email,
            role: user.role, status: user.status, timeZone: user.timeZone, adultDeclaredAt: user.adultDeclaredAt,
            healthConsentActive: consent > 0, calorieGoalDefined: goals > 0,
            createdAt: user.createdAt, updatedAt: user.updatedAt
        )
    }
}
