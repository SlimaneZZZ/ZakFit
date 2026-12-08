import Foundation
import Vapor

/// Une ligne de repas, valeurs figées à l'enregistrement (RG25)
struct MealItemResponseDTO: Content {
    let id: UUID
    let foodID: UUID
    /// Code CIQUAL de l'aliment de base, null pour un aliment personnalisé
    let ciqualCode: String?
    let foodNameFr: String
    let foodNameEn: String?
    let foodIsArchived: Bool
    let quantityG: Decimal
    let foodPortionID: UUID?
    let portionLabelFr: String?
    let portionLabelEn: String?
    let portionCount: Decimal?
    let kcal: Decimal
    let proteinG: Decimal
    let carbsG: Decimal
    let fatG: Decimal
    let estimatedG: Decimal?

    var values: NutritionTotalsDTO { .init(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG) }

    // Les champs facultatifs sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(foodID, forKey: .foodID)
        try c.encode(ciqualCode, forKey: .ciqualCode)
        try c.encode(foodNameFr, forKey: .foodNameFr)
        try c.encode(foodNameEn, forKey: .foodNameEn)
        try c.encode(foodIsArchived, forKey: .foodIsArchived)
        try c.encode(quantityG, forKey: .quantityG)
        try c.encode(foodPortionID, forKey: .foodPortionID)
        try c.encode(portionLabelFr, forKey: .portionLabelFr)
        try c.encode(portionLabelEn, forKey: .portionLabelEn)
        try c.encode(portionCount, forKey: .portionCount)
        try c.encode(kcal, forKey: .kcal)
        try c.encode(proteinG, forKey: .proteinG)
        try c.encode(carbsG, forKey: .carbsG)
        try c.encode(fatG, forKey: .fatG)
        try c.encode(estimatedG, forKey: .estimatedG)
    }
}

/// Un repas, ses lignes et son total (RG26)
struct MealResponseDTO: Content {
    let id: UUID
    let mealType: MealType
    let eatenOn: LocalDate
    let origin: MealOrigin
    let items: [MealItemResponseDTO]
    let totals: NutritionTotalsDTO
    let createdAt: Date
    let updatedAt: Date
}

/// Les repas d'un jour et leur total
struct MealDayDTO: Content {
    let date: LocalDate
    let meals: [MealResponseDTO]
    let totals: NutritionTotalsDTO
}

/// Repas d'un jour ou d'une plage, groupés par jour (UC18)
struct MealDaysResponseDTO: Content {
    let from: LocalDate
    let to: LocalDate
    let days: [MealDayDTO]
    let totals: NutritionTotalsDTO
}
