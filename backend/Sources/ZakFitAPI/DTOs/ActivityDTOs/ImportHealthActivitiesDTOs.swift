import Foundation
import Vapor

/// Lot de séances lues dans Santé (UC26), 1 à 500
struct ImportHealthActivitiesDTO: Content {
    let workouts: [HealthWorkoutInputDTO]
}

/// Une séance de Santé. Le décodage est tolérant : un élément mal formé est compté dans `rejected`
/// au lieu de faire échouer tout le lot (05-contrat-api.md §5).
struct HealthWorkoutInputDTO: Content {
    let healthUUID: UUID?
    /// Texte brut reçu, gardé pour la référence d'un élément refusé
    let healthUUIDText: String?
    let healthWorkoutType: String?
    let performedAt: Date?
    let durationMin: Int?
    let kcal: Decimal?
    /// `kcal` présent, mais ni null ni un nombre
    let kcalIsMalformed: Bool

    enum CodingKeys: String, CodingKey {
        case healthUUID, healthWorkoutType, performedAt, durationMin, kcal
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        healthUUIDText = try? c.decode(String.self, forKey: .healthUUID)
        healthUUID = healthUUIDText.flatMap(UUID.init(uuidString:))
        healthWorkoutType = try? c.decode(String.self, forKey: .healthWorkoutType)
        performedAt = try? c.decode(Date.self, forKey: .performedAt)
        durationMin = try? c.decode(Int.self, forKey: .durationMin)
        // kcal facultatif : absent ou null, c'est « à estimer » ; présent et illisible, c'est une erreur
        if c.contains(.kcal), (try? c.decodeNil(forKey: .kcal)) != true {
            kcal = try? c.decode(Decimal.self, forKey: .kcal)
            kcalIsMalformed = kcal == nil
        } else {
            kcal = nil
            kcalIsMalformed = false
        }
    }

    // Requête seulement : jamais encodé
    func encode(to encoder: any Encoder) throws {}
}

/// Élément refusé, avec sa raison en français
struct ImportRejectionDTO: Content, Equatable {
    /// healthUUID, ou jour de l'élément s'il n'a pas d'identifiant lisible
    let reference: String
    let reason: String
}

/// Résultat d'un import (schéma ActivityImportResult)
struct ActivityImportResultDTO: Content {
    var received: Int
    var imported = 0
    var skippedDuplicates = 0
    var skippedIgnored = 0
    var skippedOwnSource = 0
    var skippedUnmapped = 0
    var rejected: [ImportRejectionDTO] = []

    init(received: Int) {
        self.received = received
    }
}
