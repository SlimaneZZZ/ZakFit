import Foundation
import Vapor

struct HealthProfileResponseDTO: Content {
    let id: UUID
    let birthYear: Int?
    let sex: Sex?
    let heightCm: Int?
    let activityLevel: ActivityLevel?
    let goalOrientation: GoalOrientation?
    let meatPreference: MeatPreference?
    let isVegetarian: Bool
    let isVegan: Bool
    let allergens: [AllergenResponseDTO]
    /// Poids de la dernière pesée (RG39), non stocké à part
    let currentWeightKg: Double?
    let currentWeightOn: LocalDate?
    /// Année, sexe, taille, niveau, orientation et une pesée sont connus (RG34)
    let isComplete: Bool
    /// Âge hors de 19 à 78 ans, la plage de Mifflin-St Jeor (RG12)
    let ageOutsideFormulaRange: Bool
    let updatedAt: Date

    // Les champs facultatifs sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(birthYear, forKey: .birthYear)
        try c.encode(sex, forKey: .sex)
        try c.encode(heightCm, forKey: .heightCm)
        try c.encode(activityLevel, forKey: .activityLevel)
        try c.encode(goalOrientation, forKey: .goalOrientation)
        try c.encode(meatPreference, forKey: .meatPreference)
        try c.encode(isVegetarian, forKey: .isVegetarian)
        try c.encode(isVegan, forKey: .isVegan)
        try c.encode(allergens, forKey: .allergens)
        try c.encode(currentWeightKg, forKey: .currentWeightKg)
        try c.encode(currentWeightOn, forKey: .currentWeightOn)
        try c.encode(isComplete, forKey: .isComplete)
        try c.encode(ageOutsideFormulaRange, forKey: .ageOutsideFormulaRange)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}
