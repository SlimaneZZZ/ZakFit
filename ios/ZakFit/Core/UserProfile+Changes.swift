import Foundation

extension UserProfile {
    // Copie avec quelques champs changés (compte modifié, fuseau, consentement retiré, objectif défini).
    func replacing(
        firstName: String? = nil,
        lastName: String? = nil,
        email: String? = nil,
        timeZone: String? = nil,
        healthConsentActive: Bool? = nil,
        calorieGoalDefined: Bool? = nil
    ) -> UserProfile {
        UserProfile(
            id: id,
            firstName: firstName ?? self.firstName,
            lastName: lastName ?? self.lastName,
            email: email ?? self.email,
            role: role,
            status: status,
            timeZone: timeZone ?? self.timeZone,
            healthConsentActive: healthConsentActive ?? self.healthConsentActive,
            calorieGoalDefined: calorieGoalDefined ?? self.calorieGoalDefined
        )
    }
}
