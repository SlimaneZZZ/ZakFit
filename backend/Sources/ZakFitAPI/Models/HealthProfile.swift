import Fluent
import Foundation

/// Table `health_profile` (RG10, RG12 à RG16). Les allergènes déclarés sont dans `health_profile_allergen`.
final class HealthProfile: Model, @unchecked Sendable {
    static let schema = "health_profile"

    @ID(custom: "id_health_profile", generatedBy: .user)
    var id: UUID?

    @OptionalField(key: "birth_year")
    var birthYear: Int?

    @OptionalField(key: "sex")
    var sex: Sex?

    @OptionalField(key: "height_cm")
    var heightCm: Int?

    @OptionalField(key: "activity_level")
    var activityLevel: ActivityLevel?

    @OptionalField(key: "goal_orientation")
    var goalOrientation: GoalOrientation?

    @OptionalField(key: "meat_preference")
    var meatPreference: MeatPreference?

    @Field(key: "is_vegetarian")
    var isVegetarian: Bool

    @Field(key: "is_vegan")
    var isVegan: Bool

    @Field(key: "updated_at")
    var updatedAt: Date

    @Field(key: "id_user")
    var userID: UUID

    init() {}

    /// Profil vide, créé avec le consentement
    init(userID: UUID, now: Date) {
        self.id = UUID()
        self.isVegetarian = false
        self.isVegan = false
        self.updatedAt = now
        self.userID = userID
    }
}
