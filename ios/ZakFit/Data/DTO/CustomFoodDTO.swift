import Foundation

// Corps de POST /appios/foods (CreateCustomFoodDTO). Les champs nil ne sont pas envoyés ; une étiquette absente vaut false.
// `labelsVerified` n'est jamais envoyé : l'app ne prétend pas avoir vérifié les étiquettes (RG21).
struct CreateCustomFoodRequest: Encodable, Sendable {
    struct Portion: Encodable, Sendable {
        let labelFr: String
        let grams: Decimal
    }

    let nameFr: String
    let kcal100g: Decimal
    let protein100g: Decimal
    let carbs100g: Decimal
    let fat100g: Decimal
    let fiber100g: Decimal?
    let alcohol100g: Decimal?
    let foodGroupID: UUID?
    let containsMeat: Bool
    let containsPork: Bool
    let containsAnimalProduct: Bool
    let containsAlcohol: Bool
    let allergenIDs: [UUID]
    let portions: [Portion]

    init(_ draft: CustomFoodDraft) {
        nameFr = draft.nameFr.trimmingCharacters(in: .whitespacesAndNewlines)
        kcal100g = draft.kcal
        protein100g = draft.protein
        carbs100g = draft.carbs
        fat100g = draft.fat
        fiber100g = draft.fiber
        alcohol100g = draft.alcohol
        foodGroupID = draft.foodGroupID
        containsMeat = draft.containsMeat
        containsPork = draft.containsPork
        containsAnimalProduct = draft.containsAnimalProduct
        containsAlcohol = draft.containsAlcohol
        allergenIDs = draft.allergenIDs
        portions = draft.portion.map {
            [Portion(labelFr: $0.label.trimmingCharacters(in: .whitespacesAndNewlines), grams: $0.grams)]
        } ?? []
    }
}

// Réponse de DELETE /appios/foods/{id}.
struct DeletionOutcomeResponse: Decodable, Sendable {
    let id: UUID
    let outcome: FoodDeletionOutcome
}
