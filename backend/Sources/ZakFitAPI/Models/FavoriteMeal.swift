import Fluent
import Foundation

/// Table `favorite_meal` (RG27). Le nom est unique pour un utilisateur (`uq_favorite_meal_name`).
final class FavoriteMeal: Model, @unchecked Sendable {
    static let schema = "favorite_meal"

    @ID(custom: "id_favorite_meal", generatedBy: .user)
    var id: UUID?

    @Field(key: "name")
    var name: String

    @Field(key: "created_at")
    var createdAt: Date

    @Field(key: "id_user")
    var userID: UUID

    init() {}

    init(name: String, userID: UUID, now: Date) {
        self.id = UUID()
        self.name = name
        self.createdAt = now
        self.userID = userID
    }
}
