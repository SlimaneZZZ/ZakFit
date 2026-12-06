import Foundation
import Vapor

/// Type d'activité du Compendium 2024 (UC35, RG29). Le code et le MET sont recopiés tels quels ;
/// la difficulté, absente ou null, est tirée du MET.
struct CreateActivityTypeDTO: Content {
    let compendiumCode: String
    let nameFr: String
    let nameEn: String
    let met: Decimal
    let difficulty: Difficulty?
    let instructionsFr: String?
    let instructionsEn: String?
    let activityCategoryID: UUID
    let muscleGroupIDs: [UUID]?
}

/// Champs absents inchangés ; null efface des instructions ; `muscleGroupIDs` remplace la liste.
/// `met` et `compendiumCode` ne se modifient jamais : leur seule présence est relevée, pour répondre 400 (RG29).
struct UpdateActivityTypeDTO: Content {
    let nameFr: Patch<String>
    let nameEn: Patch<String>
    let difficulty: Patch<Difficulty>
    let instructionsFr: Patch<String>
    let instructionsEn: Patch<String>
    let activityCategoryID: Patch<UUID>
    let muscleGroupIDs: Patch<[UUID]>
    let isArchived: Patch<Bool>
    /// Champs interdits présents dans le corps, même à null
    let immutableFields: [String]
    /// Aucun champ connu dans le corps
    let isEmpty: Bool

    enum CodingKeys: String, CodingKey {
        case nameFr, nameEn, difficulty, instructionsFr, instructionsEn, activityCategoryID, muscleGroupIDs, isArchived
        case met, compendiumCode
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Détecté avant tout décodage : un `met` envoyé, quel que soit son type, répond 400 en français
        immutableFields = [CodingKeys.met, .compendiumCode].filter(c.contains).map(\.stringValue)
        nameFr = try c.decodePatch(String.self, forKey: .nameFr)
        nameEn = try c.decodePatch(String.self, forKey: .nameEn)
        difficulty = try c.decodePatch(Difficulty.self, forKey: .difficulty)
        instructionsFr = try c.decodePatch(String.self, forKey: .instructionsFr)
        instructionsEn = try c.decodePatch(String.self, forKey: .instructionsEn)
        activityCategoryID = try c.decodePatch(UUID.self, forKey: .activityCategoryID)
        muscleGroupIDs = try c.decodePatch([UUID].self, forKey: .muscleGroupIDs)
        isArchived = try c.decodePatch(Bool.self, forKey: .isArchived)
        isEmpty = c.allKeys.isEmpty
    }

    // Requête seulement : jamais encodé
    func encode(to encoder: any Encoder) throws {}
}
