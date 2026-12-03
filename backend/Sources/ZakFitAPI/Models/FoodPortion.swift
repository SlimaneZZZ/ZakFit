import Fluent
import Foundation

/// Table `food_portion` (RG20) : une unité d'un aliment, avec son poids en grammes
final class FoodPortion: Model, @unchecked Sendable {
    static let schema = "food_portion"

    @ID(custom: "id_food_portion", generatedBy: .user)
    var id: UUID?

    @Field(key: "label_fr")
    var labelFr: String

    @OptionalField(key: "label_en")
    var labelEn: String?

    @Field(key: "grams")
    var grams: Decimal

    @OptionalField(key: "provenance")
    var provenance: String?

    @Field(key: "id_food")
    var foodID: UUID

    init() {}

    init(labelFr: String, labelEn: String?, grams: Decimal, foodID: UUID) {
        self.id = UUID()
        self.labelFr = labelFr
        self.labelEn = labelEn
        self.grams = grams
        self.provenance = nil
        self.foodID = foodID
    }
}
