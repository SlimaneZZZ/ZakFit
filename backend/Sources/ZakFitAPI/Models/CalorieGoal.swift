import Fluent
import Foundation

/// Table `calorie_goal` (RG34 à RG36) : un objectif par compte (`uq_calorie_goal_id_user`).
/// En mode calculé, `manual_kcal` est vide et la cible vient de la formule (ck_calorie_goal_mode).
final class CalorieGoal: Model, @unchecked Sendable {
    static let schema = "calorie_goal"

    @ID(custom: "id_calorie_goal", generatedBy: .user)
    var id: UUID?

    @Field(key: "mode")
    var mode: CalorieGoalMode

    @OptionalField(key: "manual_kcal")
    var manualKcal: Int?

    @Field(key: "protein_g_target")
    var proteinGTarget: Int

    @Field(key: "carbs_g_target")
    var carbsGTarget: Int

    @Field(key: "fat_g_target")
    var fatGTarget: Int

    /// RG36 : grammes fixés par l'utilisateur, plus recalculés
    @Field(key: "macros_custom")
    var macrosCustom: Bool

    @Field(key: "updated_at")
    var updatedAt: Date

    @Field(key: "id_user")
    var userID: UUID

    init() {}

    init(userID: UUID, now: Date) {
        self.id = UUID()
        self.mode = .manual
        self.manualKcal = nil
        self.proteinGTarget = 0
        self.carbsGTarget = 0
        self.fatGTarget = 0
        self.macrosCustom = false
        self.updatedAt = now
        self.userID = userID
    }
}
