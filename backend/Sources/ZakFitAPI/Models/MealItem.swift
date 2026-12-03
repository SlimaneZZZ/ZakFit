import Fluent
import Foundation

/// Table `meal_item`. Les valeurs nutritionnelles sont calculées par l'API et figées à l'enregistrement (RG24, RG25).
final class MealItem: Model, @unchecked Sendable {
    static let schema = "meal_item"

    @ID(custom: "id_meal_item", generatedBy: .user)
    var id: UUID?

    @Field(key: "quantity_g")
    var quantityG: Decimal

    @OptionalField(key: "portion_count")
    var portionCount: Decimal?

    @Field(key: "kcal")
    var kcal: Decimal

    @Field(key: "protein_g")
    var proteinG: Decimal

    @Field(key: "carbs_g")
    var carbsG: Decimal

    @Field(key: "fat_g")
    var fatG: Decimal

    /// Grammes proposés par l'analyse photo avant correction (RG28)
    @OptionalField(key: "estimated_g")
    var estimatedG: Decimal?

    @Field(key: "id_meal")
    var mealID: UUID

    @Field(key: "id_food")
    var foodID: UUID

    @OptionalField(key: "id_food_portion")
    var foodPortionID: UUID?

    init() {}

    init(mealID: UUID, line: ResolvedLine, estimatedG: Decimal?) {
        self.id = UUID()
        self.mealID = mealID
        self.estimatedG = estimatedG
        apply(line)
    }

    /// Quantité, unité et valeurs recalculées d'une ligne
    func apply(_ line: ResolvedLine) {
        foodID = line.foodID
        quantityG = line.quantityG
        foodPortionID = line.foodPortionID
        portionCount = line.portionCount
        kcal = line.values.kcal
        proteinG = line.values.proteinG
        carbsG = line.values.carbsG
        fatG = line.values.fatG
    }
}
