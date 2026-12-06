import Fluent
import Foundation

/// Table `calorie_target_history` (RG52) : versions datées et figées de la cible et des macros.
/// Une version par jour au plus (`uq_calorie_target_history_day`) ; elle vaut jusqu'à la veille de la suivante.
final class CalorieTargetHistory: Model, @unchecked Sendable {
    static let schema = "calorie_target_history"

    @ID(custom: "id_calorie_target_history", generatedBy: .user)
    var id: UUID?

    @Field(key: "effective_from")
    var effectiveFrom: LocalDate

    @Field(key: "kcal_target")
    var kcalTarget: Int

    @Field(key: "protein_g_target")
    var proteinGTarget: Int

    @Field(key: "carbs_g_target")
    var carbsGTarget: Int

    @Field(key: "fat_g_target")
    var fatGTarget: Int

    @Field(key: "mode")
    var mode: CalorieGoalMode

    @Field(key: "id_calorie_goal")
    var calorieGoalID: UUID

    init() {}
}
