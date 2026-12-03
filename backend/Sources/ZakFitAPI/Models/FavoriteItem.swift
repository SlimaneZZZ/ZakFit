import Fluent
import Foundation

/// Table `favorite_item` : aliment, quantité et unité, sans valeurs stockées (recalculées à la lecture, RG27)
final class FavoriteItem: Model, @unchecked Sendable {
    static let schema = "favorite_item"

    @ID(custom: "id_favorite_item", generatedBy: .user)
    var id: UUID?

    @Field(key: "quantity_g")
    var quantityG: Decimal

    @OptionalField(key: "portion_count")
    var portionCount: Decimal?

    @Field(key: "id_favorite_meal")
    var favoriteMealID: UUID

    @Field(key: "id_food")
    var foodID: UUID

    @OptionalField(key: "id_food_portion")
    var foodPortionID: UUID?

    init() {}

    init(favoriteMealID: UUID, line: ResolvedLine) {
        self.id = UUID()
        self.favoriteMealID = favoriteMealID
        self.foodID = line.foodID
        self.quantityG = line.quantityG
        self.foodPortionID = line.foodPortionID
        self.portionCount = line.portionCount
    }
}
