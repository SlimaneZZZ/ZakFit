import Foundation
import Vapor

/// Une séance, avec le nom de son type et le code de sa catégorie (schéma Activity)
struct ActivityResponseDTO: Content {
    let id: UUID
    let performedAt: Date
    /// Jour local figé à l'enregistrement, calculé par l'API (RG38)
    let performedOn: LocalDate
    let durationMin: Int
    /// Vide si non renseignées (RG31)
    let kcal: Decimal?
    let kcalStatus: KcalStatus
    let source: DataSource
    let healthUUID: UUID?
    let activityTypeID: UUID
    let activityTypeNameFr: String
    let activityTypeNameEn: String
    let activityCategoryID: UUID
    let activityCategoryCode: String
    let createdAt: Date
    let updatedAt: Date

    // Les champs facultatifs sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(performedAt, forKey: .performedAt)
        try c.encode(performedOn, forKey: .performedOn)
        try c.encode(durationMin, forKey: .durationMin)
        try c.encode(kcal, forKey: .kcal)
        try c.encode(kcalStatus, forKey: .kcalStatus)
        try c.encode(source, forKey: .source)
        try c.encode(healthUUID, forKey: .healthUUID)
        try c.encode(activityTypeID, forKey: .activityTypeID)
        try c.encode(activityTypeNameFr, forKey: .activityTypeNameFr)
        try c.encode(activityTypeNameEn, forKey: .activityTypeNameEn)
        try c.encode(activityCategoryID, forKey: .activityCategoryID)
        try c.encode(activityCategoryCode, forKey: .activityCategoryCode)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}
