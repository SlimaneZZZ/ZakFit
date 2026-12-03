import Foundation
import Vapor

/// Détail d'un aliment : valeurs pour 100 g, étiquettes, allergènes, unités et compatibilité (RG19 à RG21)
struct FoodDetailResponseDTO: Content {
    let id: UUID
    let ciqualCode: String?
    let nameFr: String
    let nameEn: String?
    let kcal100g: Decimal
    let protein100g: Decimal
    let carbs100g: Decimal
    let fat100g: Decimal
    let fiber100g: Decimal?
    let alcohol100g: Decimal?
    let containsMeat: Bool
    let containsPork: Bool
    let containsAnimalProduct: Bool
    let containsAlcohol: Bool
    let labelsVerified: Bool
    let isArchived: Bool
    let isCustom: Bool
    let foodGroup: FoodGroupResponseDTO?
    let allergens: [AllergenResponseDTO]
    let portions: [FoodPortionResponseDTO]
    let compatibility: CompatibilityDTO
    let createdAt: Date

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
        try c.encode(fiber100g, forKey: .fiber100g)
        try c.encode(alcohol100g, forKey: .alcohol100g)
        try c.encode(containsMeat, forKey: .containsMeat)
        try c.encode(containsPork, forKey: .containsPork)
        try c.encode(containsAnimalProduct, forKey: .containsAnimalProduct)
        try c.encode(containsAlcohol, forKey: .containsAlcohol)
        try c.encode(labelsVerified, forKey: .labelsVerified)
        try c.encode(isArchived, forKey: .isArchived)
        try c.encode(isCustom, forKey: .isCustom)
        try c.encode(foodGroup, forKey: .foodGroup)
        try c.encode(allergens, forKey: .allergens)
        try c.encode(portions, forKey: .portions)
        try c.encode(compatibility, forKey: .compatibility)
        try c.encode(createdAt, forKey: .createdAt)
    }
}
