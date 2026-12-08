import Foundation
import Vapor

/// Une ligne de favori, avec ses valeurs calculées sur les valeurs actuelles de l'aliment (non stockées, RG27)
struct FavoriteItemResponseDTO: Content {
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
    let currentValues: NutritionTotalsDTO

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
        try c.encode(currentValues, forKey: .currentValues)
    }
}

struct FavoriteMealResponseDTO: Content {
    let id: UUID
    let name: String
    let createdAt: Date
    let items: [FavoriteItemResponseDTO]
    let totals: NutritionTotalsDTO
}
