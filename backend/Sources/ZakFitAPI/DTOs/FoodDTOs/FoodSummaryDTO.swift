import Foundation
import Vapor

/// Un résultat de la recherche d'aliments, valeurs pour 100 g
struct FoodSummaryDTO: Content {
    let id: UUID
    /// Code CIQUAL de l'aliment de base, null pour un aliment personnalisé
    let ciqualCode: String?
    let nameFr: String
    let nameEn: String?
    let kcal100g: Decimal
    let protein100g: Decimal
    let carbs100g: Decimal
    let fat100g: Decimal
    let foodGroupID: UUID?
    let isCustom: Bool
    let isArchived: Bool
    let compatibility: CompatibilityDTO

    // Les champs facultatifs sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(ciqualCode, forKey: .ciqualCode)
        try c.encode(nameFr, forKey: .nameFr)
        try c.encode(nameEn, forKey: .nameEn)
        try c.encode(kcal100g, forKey: .kcal100g)
        try c.encode(protein100g, forKey: .protein100g)
        try c.encode(carbs100g, forKey: .carbs100g)
        try c.encode(fat100g, forKey: .fat100g)
        try c.encode(foodGroupID, forKey: .foodGroupID)
        try c.encode(isCustom, forKey: .isCustom)
        try c.encode(isArchived, forKey: .isArchived)
        try c.encode(compatibility, forKey: .compatibility)
    }
}
