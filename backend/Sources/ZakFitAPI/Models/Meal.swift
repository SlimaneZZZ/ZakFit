import Fluent
import Foundation

/// Table `meal` (RG23 à RG28). `eaten_on` est le jour local, figé à l'enregistrement (RG38).
final class Meal: Model, @unchecked Sendable {
    static let schema = "meal"

    @ID(custom: "id_meal", generatedBy: .user)
    var id: UUID?

    @Field(key: "meal_type")
    var mealType: MealType

    @Field(key: "eaten_on")
    var eatenOn: LocalDate

    @Field(key: "origin")
    var origin: MealOrigin

    @Field(key: "created_at")
    var createdAt: Date

    @Field(key: "updated_at")
    var updatedAt: Date

    @Field(key: "id_user")
    var userID: UUID

    init() {}

    init(mealType: MealType, eatenOn: LocalDate, origin: MealOrigin, userID: UUID, now: Date) {
        self.id = UUID()
        self.mealType = mealType
        self.eatenOn = eatenOn
        self.origin = origin
        self.createdAt = now
        self.updatedAt = now
        self.userID = userID
    }
}
