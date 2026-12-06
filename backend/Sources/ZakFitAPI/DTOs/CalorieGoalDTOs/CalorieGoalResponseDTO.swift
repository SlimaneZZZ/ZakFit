import Foundation
import Vapor

/// Avertissements affichés sans refuser (RG12, RG35, RG36)
enum CalorieGoalWarning: String, Codable, Sendable {
    case belowRestingEnergy = "below_resting_energy"
    case macrosEnergyMismatch = "macros_energy_mismatch"
    case macrosOutsideANSES = "macros_outside_anses"
    case ageOutsideFormulaRange = "age_outside_formula_range"
}

/// Objectif calorique avec sa cible effective (schéma CalorieGoalResponse)
struct CalorieGoalResponseDTO: Content {
    /// Détail du calcul en mode computed (schéma CalorieGoalComputation)
    struct Computation: Content, Equatable {
        let restingKcal: Int
        let pal: Decimal
        let totalKcal: Int
        let orientationAdjustmentKcal: Int
        let floorApplied: Bool
        let ceilingApplied: Bool
    }

    let id: UUID
    let mode: CalorieGoalMode
    let manualKcal: Int?
    let effectiveKcal: Int
    /// Null en mode manual, et en mode computed quand le calcul n'est plus possible (la cible reste la dernière version)
    let computation: Computation?
    let proteinGTarget: Int
    let carbsGTarget: Int
    let fatGTarget: Int
    let macrosCustom: Bool
    let warnings: [CalorieGoalWarning]
    let updatedAt: Date

    // Les champs facultatifs sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(mode, forKey: .mode)
        try c.encode(manualKcal, forKey: .manualKcal)
        try c.encode(effectiveKcal, forKey: .effectiveKcal)
        try c.encode(computation, forKey: .computation)
        try c.encode(proteinGTarget, forKey: .proteinGTarget)
        try c.encode(carbsGTarget, forKey: .carbsGTarget)
        try c.encode(fatGTarget, forKey: .fatGTarget)
        try c.encode(macrosCustom, forKey: .macrosCustom)
        try c.encode(warnings, forKey: .warnings)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}
