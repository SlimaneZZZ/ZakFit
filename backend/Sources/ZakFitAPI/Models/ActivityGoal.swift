import Fluent
import Foundation

/// Table `activity_goal` (RG37). Les colonnes générées `category_key` et `current_flag` ne sont pas déclarées :
/// la base les calcule, et l'index unique `uq_activity_goal` garantit un seul objectif en cours par trio
/// métrique, période, catégorie.
final class ActivityGoal: Model, @unchecked Sendable {
    static let schema = "activity_goal"

    @ID(custom: "id_activity_goal", generatedBy: .user)
    var id: UUID?

    @Field(key: "metric")
    var metric: GoalMetric

    @Field(key: "period")
    var period: GoalPeriod

    @Field(key: "target_value")
    var targetValue: Int

    @Field(key: "valid_from")
    var validFrom: LocalDate

    /// Vide tant que l'objectif est en cours
    @OptionalField(key: "valid_to")
    var validTo: LocalDate?

    @Field(key: "created_at")
    var createdAt: Date

    @Field(key: "id_user")
    var userID: UUID

    /// Vide pour toutes les catégories
    @OptionalField(key: "id_activity_category")
    var activityCategoryID: UUID?

    init() {}

    init(metric: GoalMetric, period: GoalPeriod, activityCategoryID: UUID?, targetValue: Int,
         validFrom: LocalDate, userID: UUID, now: Date) {
        self.id = UUID()
        self.metric = metric
        self.period = period
        self.activityCategoryID = activityCategoryID
        self.targetValue = targetValue
        self.validFrom = validFrom
        self.validTo = nil
        self.createdAt = now
        self.userID = userID
    }
}
