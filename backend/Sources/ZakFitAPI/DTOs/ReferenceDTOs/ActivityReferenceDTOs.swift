import Foundation
import Vapor

/// Groupe musculaire (RG29)
struct MuscleGroupResponseDTO: Content {
    let id: UUID
    let code: String
    let nameFr: String
    let nameEn: String
}

/// Catégorie d'activité (RG29)
struct ActivityCategoryResponseDTO: Content {
    let id: UUID
    let code: String
    let nameFr: String
    let nameEn: String
}

/// Type d'activité du Compendium, sans sa catégorie (schéma ActivityTypeSummary)
struct ActivityTypeSummaryDTO: Content {
    let id: UUID
    let compendiumCode: String
    let nameFr: String
    let nameEn: String
    /// MET brut du Compendium 2024, jamais modifié (RG29)
    let met: Decimal
    let difficulty: Difficulty
    let instructionsFr: String?
    let instructionsEn: String?
    let isArchived: Bool
    let activityCategoryID: UUID
    let muscleGroups: [MuscleGroupResponseDTO]

    // Les champs facultatifs sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(compendiumCode, forKey: .compendiumCode)
        try c.encode(nameFr, forKey: .nameFr)
        try c.encode(nameEn, forKey: .nameEn)
        try c.encode(met, forKey: .met)
        try c.encode(difficulty, forKey: .difficulty)
        try c.encode(instructionsFr, forKey: .instructionsFr)
        try c.encode(instructionsEn, forKey: .instructionsEn)
        try c.encode(isArchived, forKey: .isArchived)
        try c.encode(activityCategoryID, forKey: .activityCategoryID)
        try c.encode(muscleGroups, forKey: .muscleGroups)
    }
}

/// Type d'activité avec sa catégorie (schéma ActivityType)
struct ActivityTypeResponseDTO: Content {
    let id: UUID
    let compendiumCode: String
    let nameFr: String
    let nameEn: String
    let met: Decimal
    let difficulty: Difficulty
    let instructionsFr: String?
    let instructionsEn: String?
    let isArchived: Bool
    let activityCategoryID: UUID
    let muscleGroups: [MuscleGroupResponseDTO]
    let activityCategory: ActivityCategoryResponseDTO

    init(_ type: ActivityTypeSummaryDTO, category: ActivityCategoryResponseDTO) {
        id = type.id
        compendiumCode = type.compendiumCode
        nameFr = type.nameFr
        nameEn = type.nameEn
        met = type.met
        difficulty = type.difficulty
        instructionsFr = type.instructionsFr
        instructionsEn = type.instructionsEn
        isArchived = type.isArchived
        activityCategoryID = type.activityCategoryID
        muscleGroups = type.muscleGroups
        activityCategory = category
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(compendiumCode, forKey: .compendiumCode)
        try c.encode(nameFr, forKey: .nameFr)
        try c.encode(nameEn, forKey: .nameEn)
        try c.encode(met, forKey: .met)
        try c.encode(difficulty, forKey: .difficulty)
        try c.encode(instructionsFr, forKey: .instructionsFr)
        try c.encode(instructionsEn, forKey: .instructionsEn)
        try c.encode(isArchived, forKey: .isArchived)
        try c.encode(activityCategoryID, forKey: .activityCategoryID)
        try c.encode(muscleGroups, forKey: .muscleGroups)
        try c.encode(activityCategory, forKey: .activityCategory)
    }
}

/// Catégorie et ses types non archivés (schéma ActivityCategoryWithTypes)
struct ActivityCategoryWithTypesDTO: Content {
    let id: UUID
    let code: String
    let nameFr: String
    let nameEn: String
    let activityTypes: [ActivityTypeSummaryDTO]
}
