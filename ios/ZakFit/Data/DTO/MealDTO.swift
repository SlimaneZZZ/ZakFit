import Foundation

struct NutritionTotalsResponse: Decodable, Sendable {
    let kcal: Decimal
    let proteinG: Decimal
    let carbsG: Decimal
    let fatG: Decimal

    var totals: NutritionTotals {
        NutritionTotals(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG)
    }
}

struct MealItemResponse: Decodable, Sendable {
    let id: UUID
    let foodID: UUID
    // Ajouté à l'API le 07/12 : absent d'une réponse plus ancienne, d'où le décodage facultatif.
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

    var line: MealLine {
        var portion: MealLinePortion?
        if let foodPortionID, let portionCount {
            portion = MealLinePortion(
                id: foodPortionID,
                label: LocalizedName(fr: portionLabelFr ?? "", en: portionLabelEn),
                count: portionCount
            )
        }
        return MealLine(
            id: id,
            foodID: foodID,
            ciqualCode: ciqualCode,
            foodName: LocalizedName(fr: foodNameFr, en: foodNameEn),
            foodIsArchived: foodIsArchived,
            quantityG: quantityG,
            portion: portion,
            values: NutritionTotals(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG),
            estimatedG: estimatedG
        )
    }
}

struct MealResponse: Decodable, Sendable {
    let id: UUID
    let mealType: MealType
    let eatenOn: LocalDate
    let origin: MealOrigin
    let items: [MealItemResponse]
    let totals: NutritionTotalsResponse
    let createdAt: Date
    let updatedAt: Date

    var meal: Meal {
        Meal(
            id: id,
            mealType: mealType,
            eatenOn: eatenOn,
            origin: origin,
            lines: items.map(\.line),
            totals: totals.totals,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

// Réponse de GET /appios/meals : seuls les jours qui ont un repas sont présents.
struct MealDaysResponse: Decodable, Sendable {
    struct Day: Decodable, Sendable {
        let date: LocalDate
        let meals: [MealResponse]
        let totals: NutritionTotalsResponse
    }

    let from: LocalDate
    let to: LocalDate
    let days: [Day]
    let totals: NutritionTotalsResponse
}

// Ligne envoyée : soit `quantityG`, soit `foodPortionID` et `portionCount` (RG24). Les nil ne sont pas envoyés.
// `estimatedG` n'est envoyé qu'à la création d'un repas photo : l'API le refuse pour une autre origine (RG28).
struct LineInputRequest: Encodable, Sendable {
    let id: UUID?
    let foodID: UUID
    let quantityG: Decimal?
    let foodPortionID: UUID?
    let portionCount: Decimal?
    let estimatedG: Decimal?

    init(_ line: MealLineInput, sendsEstimate: Bool = false) {
        id = line.id
        foodID = line.foodID
        estimatedG = sendsEstimate ? line.estimatedG : nil
        switch line.quantity {
        case .grams(let grams):
            quantityG = grams
            foodPortionID = nil
            portionCount = nil
        case .units(let portionID, let count):
            quantityG = nil
            foodPortionID = portionID
            portionCount = count
        }
    }
}

// Corps de POST /appios/meals.
struct CreateMealRequest: Encodable, Sendable {
    let mealType: MealType
    let eatenOn: LocalDate
    let origin: MealOrigin
    let items: [LineInputRequest]

    init(_ draft: MealDraft, origin: MealOrigin) {
        mealType = draft.mealType
        eatenOn = draft.eatenOn
        self.origin = origin
        items = draft.lines.map { LineInputRequest($0, sendsEstimate: origin == .photo) }
    }
}

// Corps de PUT /appios/meals/{id} : la liste complète des lignes, l'origine ne change pas, sans `estimatedG`.
struct UpdateMealRequest: Encodable, Sendable {
    let mealType: MealType
    let eatenOn: LocalDate
    let items: [LineInputRequest]

    init(_ draft: MealDraft) {
        mealType = draft.mealType
        eatenOn = draft.eatenOn
        items = draft.lines.map { LineInputRequest($0, sendsEstimate: false) }
    }
}
