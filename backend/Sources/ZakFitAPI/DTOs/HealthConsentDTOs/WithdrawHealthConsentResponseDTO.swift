import Vapor

/// Retrait du consentement, avec le décompte de ce qui a été effacé (RG11)
struct WithdrawHealthConsentResponseDTO: Content {
    struct Erased: Content {
        let healthProfile: Bool
        let weighIns: Int
        let importedActivities: Int
        let activeEnergyDays: Int
        let estimatedKcalCleared: Int
        let computedTargetVersions: Int
    }

    let consent: HealthConsentResponseDTO
    let erased: Erased
    /// Mode après le retrait, null s'il n'y avait pas d'objectif
    let calorieGoalMode: CalorieGoalMode?
    let manualKcal: Int?

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(consent, forKey: .consent)
        try c.encode(erased, forKey: .erased)
        try c.encode(calorieGoalMode, forKey: .calorieGoalMode)
        try c.encode(manualKcal, forKey: .manualKcal)
    }
}
