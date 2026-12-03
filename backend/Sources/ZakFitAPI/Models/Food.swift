import Fluent
import Foundation

/// Table `food` (RG18 à RG22). Un aliment de base n'a pas de propriétaire ; un aliment personnalisé
/// appartient à son créateur (`id_user`), seul à le voir (RG19). Ses allergènes sont dans `food_allergen`.
final class Food: Model, @unchecked Sendable {
    static let schema = "food"

    @ID(custom: "id_food", generatedBy: .user)
    var id: UUID?

    @OptionalField(key: "ciqual_code")
    var ciqualCode: String?

    @Field(key: "name_fr")
    var nameFr: String

    @OptionalField(key: "name_en")
    var nameEn: String?

    @Field(key: "kcal_100g")
    var kcal100g: Decimal

    @Field(key: "protein_100g")
    var protein100g: Decimal

    @Field(key: "carbs_100g")
    var carbs100g: Decimal

    @Field(key: "fat_100g")
    var fat100g: Decimal

    @OptionalField(key: "fiber_100g")
    var fiber100g: Decimal?

    @OptionalField(key: "alcohol_100g")
    var alcohol100g: Decimal?

    @Field(key: "contains_meat")
    var containsMeat: Bool

    @Field(key: "contains_pork")
    var containsPork: Bool

    @Field(key: "contains_animal_product")
    var containsAnimalProduct: Bool

    @Field(key: "contains_alcohol")
    var containsAlcohol: Bool

    @Field(key: "labels_verified")
    var labelsVerified: Bool

    @Field(key: "is_archived")
    var isArchived: Bool

    @Field(key: "created_at")
    var createdAt: Date

    @OptionalField(key: "id_food_group")
    var foodGroupID: UUID?

    @OptionalField(key: "id_user")
    var userID: UUID?

    init() {}

    /// Aliment personnalisé vide, rempli ensuite par FoodService
    init(userID: UUID, now: Date) {
        self.id = UUID()
        self.ciqualCode = nil
        self.isArchived = false
        self.createdAt = now
        self.userID = userID
    }

    var isCustom: Bool { userID != nil }
}
