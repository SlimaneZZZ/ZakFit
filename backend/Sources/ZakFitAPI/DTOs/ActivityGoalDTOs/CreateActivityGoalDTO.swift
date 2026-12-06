import Foundation
import Vapor

/// UC21, RG37 : métrique, période, catégorie facultative (vide pour toutes) et valeur strictement positive
struct CreateActivityGoalDTO: Content {
    let metric: GoalMetric
    let period: GoalPeriod
    let activityCategoryID: UUID?
    let targetValue: Int
}
