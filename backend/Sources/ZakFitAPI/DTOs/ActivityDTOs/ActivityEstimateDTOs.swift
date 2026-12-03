import Foundation
import Vapor

struct EstimateActivityDTO: Content {
    let activityTypeID: UUID
    let durationMin: Int
}

/// Raison d'une estimation impossible (RG10, RG31)
enum EstimateUnavailableReason: String, Codable, Sendable {
    case noConsent = "no_consent"
    case noWeight = "no_weight"
}

/// Estimation par MET, sans rien enregistrer (02-formules.md §6)
struct ActivityEstimateResponseDTO: Content {
    let kcal: Decimal?
    let kcalStatus: KcalStatus
    let met: Decimal
    /// Poids de la dernière pesée utilisé
    let weightKg: Decimal?
    let durationMin: Int
    let unavailableReason: EstimateUnavailableReason?
    /// Âge hors de 19 à 59 ans, la plage du Compendium adulte (RG12)
    let outsideFormulaAgeRange: Bool

    // Les champs facultatifs sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kcal, forKey: .kcal)
        try c.encode(kcalStatus, forKey: .kcalStatus)
        try c.encode(met, forKey: .met)
        try c.encode(weightKg, forKey: .weightKg)
        try c.encode(durationMin, forKey: .durationMin)
        try c.encode(unavailableReason, forKey: .unavailableReason)
        try c.encode(outsideFormulaAgeRange, forKey: .outsideFormulaAgeRange)
    }
}
