import Foundation
import Vapor

/// Champs absents inchangés. `kcal: null` explicite demande une nouvelle estimation (RG31) ;
/// null est refusé pour le type, le début et la durée.
struct UpdateActivityDTO: Content {
    let activityTypeID: Patch<UUID>
    let performedAt: Patch<Date>
    let durationMin: Patch<Int>
    let kcal: Patch<Decimal>
    let healthUUID: Patch<UUID>
    /// Aucun champ connu dans le corps
    let isEmpty: Bool

    enum CodingKeys: String, CodingKey {
        case activityTypeID, performedAt, durationMin, kcal, healthUUID
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        activityTypeID = try c.decodePatch(UUID.self, forKey: .activityTypeID)
        performedAt = try c.decodePatch(Date.self, forKey: .performedAt)
        durationMin = try c.decodePatch(Int.self, forKey: .durationMin)
        kcal = try c.decodePatch(Decimal.self, forKey: .kcal)
        healthUUID = try c.decodePatch(UUID.self, forKey: .healthUUID)
        isEmpty = c.allKeys.isEmpty
    }

    // Requête seulement : jamais encodé
    func encode(to encoder: any Encoder) throws {}
}
