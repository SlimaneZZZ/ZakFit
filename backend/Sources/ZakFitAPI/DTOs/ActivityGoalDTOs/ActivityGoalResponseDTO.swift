import Foundation
import Vapor

/// Un objectif d'activité et sa période de validité (schéma ActivityGoal, RG37)
struct ActivityGoalResponseDTO: Content {
    let id: UUID
    let metric: GoalMetric
    let period: GoalPeriod
    /// Vide pour toutes les activités
    let activityCategoryID: UUID?
    let activityCategoryCode: String?
    let targetValue: Int
    let validFrom: LocalDate
    /// Vide tant que l'objectif est en cours
    let validTo: LocalDate?
    let createdAt: Date

    // Les champs facultatifs sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(metric, forKey: .metric)
        try c.encode(period, forKey: .period)
        try c.encode(activityCategoryID, forKey: .activityCategoryID)
        try c.encode(activityCategoryCode, forKey: .activityCategoryCode)
        try c.encode(targetValue, forKey: .targetValue)
        try c.encode(validFrom, forKey: .validFrom)
        try c.encode(validTo, forKey: .validTo)
        try c.encode(createdAt, forKey: .createdAt)
    }
}
