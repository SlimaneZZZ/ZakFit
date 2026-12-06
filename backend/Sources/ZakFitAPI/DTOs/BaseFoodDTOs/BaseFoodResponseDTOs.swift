import Foundation
import Vapor

/// Détail d'un aliment de base vu du back-office (schéma FoodDetail) : la compatibilité vaut toujours null,
/// le back-office n'a pas de profil de santé (hypothèse C8)
struct BaseFoodDetailResponseDTO: Content {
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
    let compatibility: CompatibilityDTO?
    let createdAt: Date

    init(_ detail: FoodDetailResponseDTO) {
        id = detail.id
        ciqualCode = detail.ciqualCode
        nameFr = detail.nameFr
        nameEn = detail.nameEn
        kcal100g = detail.kcal100g
        protein100g = detail.protein100g
        carbs100g = detail.carbs100g
        fat100g = detail.fat100g
        fiber100g = detail.fiber100g
        alcohol100g = detail.alcohol100g
        containsMeat = detail.containsMeat
        containsPork = detail.containsPork
        containsAnimalProduct = detail.containsAnimalProduct
        containsAlcohol = detail.containsAlcohol
        labelsVerified = detail.labelsVerified
        isArchived = detail.isArchived
        isCustom = detail.isCustom
        foodGroup = detail.foodGroup
        allergens = detail.allergens
        portions = detail.portions
        compatibility = nil
        createdAt = detail.createdAt
    }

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

/// Ligne de la liste des aliments de base (schéma AdminFoodSummary, RG46)
struct AdminFoodSummaryDTO: Content {
    let id: UUID
    let ciqualCode: String?
    let nameFr: String
    let nameEn: String
    let kcal100g: Decimal
    let protein100g: Decimal
    let carbs100g: Decimal
    let fat100g: Decimal
    let foodGroupID: UUID
    let labelsVerified: Bool
    let isArchived: Bool
    /// Lignes de repas et de favoris qui l'utilisent ; 0 permet la suppression (RG46)
    let usageCount: Int
    let createdAt: Date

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
        try c.encode(labelsVerified, forKey: .labelsVerified)
        try c.encode(isArchived, forKey: .isArchived)
        try c.encode(usageCount, forKey: .usageCount)
        try c.encode(createdAt, forKey: .createdAt)
    }
}
