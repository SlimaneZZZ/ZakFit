import Foundation

// Ligne de GET /appios/favorite-meals : comme une ligne de repas, avec `currentValues` au lieu des valeurs figées.
struct FavoriteItemResponse: Decodable, Sendable {
    let id: UUID
    let foodID: UUID
    let ciqualCode: String?
    let foodNameFr: String
    let foodNameEn: String?
    let foodIsArchived: Bool
    let quantityG: Decimal
    let foodPortionID: UUID?
    let portionLabelFr: String?
    let portionLabelEn: String?
    let portionCount: Decimal?
    let currentValues: NutritionTotalsResponse

    var line: FavoriteMealLine {
        var portion: MealLinePortion?
        if let foodPortionID, let portionCount {
            portion = MealLinePortion(
                id: foodPortionID,
                label: LocalizedName(fr: portionLabelFr ?? "", en: portionLabelEn),
                count: portionCount
            )
        }
        return FavoriteMealLine(
            id: id,
            foodID: foodID,
            ciqualCode: ciqualCode,
            foodName: LocalizedName(fr: foodNameFr, en: foodNameEn),
            foodIsArchived: foodIsArchived,
            quantityG: quantityG,
            portion: portion,
            currentValues: currentValues.totals
        )
    }
}

struct FavoriteMealResponse: Decodable, Sendable {
    let id: UUID
    let name: String
    let createdAt: Date
    let items: [FavoriteItemResponse]
    let totals: NutritionTotalsResponse

    var favorite: FavoriteMeal {
        FavoriteMeal(id: id, name: name, createdAt: createdAt, lines: items.map(\.line), totals: totals.totals)
    }
}

// Corps de POST /appios/favorite-meals : un nom et les lignes, sans id (une ligne de favori n'en envoie pas).
struct CreateFavoriteMealRequest: Encodable, Sendable {
    let name: String
    let items: [LineInputRequest]

    init(name: String, lines: [MealLineInput]) {
        self.name = name
        items = lines.map { LineInputRequest(MealLineInput(id: nil, foodID: $0.foodID, quantity: $0.quantity)) }
    }
}

// Corps de PATCH /appios/favorite-meals/{id} pour un renommage : les lignes ne changent pas.
struct RenameFavoriteMealRequest: Encodable, Sendable {
    let name: String
}
