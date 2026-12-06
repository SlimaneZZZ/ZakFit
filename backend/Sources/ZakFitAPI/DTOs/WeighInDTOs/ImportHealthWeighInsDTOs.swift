import Foundation
import Vapor

/// Lot de pesées lues dans Santé (UC26), 1 à 500
struct ImportHealthWeighInsDTO: Content {
    let weighIns: [HealthWeighInInputDTO]
}

/// Une pesée de Santé. Le décodage est tolérant, comme pour les séances : un élément mal formé est compté
/// dans `rejected` au lieu de faire échouer tout le lot (05-contrat-api.md §5).
struct HealthWeighInInputDTO: Content {
    let healthUUID: UUID?
    /// Texte brut reçu, gardé pour la référence d'un élément refusé
    let healthUUIDText: String?
    let weighedOn: LocalDate?
    let weightKg: Decimal?

    enum CodingKeys: String, CodingKey {
        case healthUUID, weighedOn, weightKg
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        healthUUIDText = try? c.decode(String.self, forKey: .healthUUID)
        healthUUID = healthUUIDText.flatMap(UUID.init(uuidString:))
        weighedOn = try? c.decode(LocalDate.self, forKey: .weighedOn)
        weightKg = try? c.decode(Decimal.self, forKey: .weightKg)
    }

    // Requête seulement : jamais encodé
    func encode(to encoder: any Encoder) throws {}
}

/// Résultat d'un import de pesées (schéma WeighInImportResult)
struct WeighInImportResultDTO: Content {
    var received: Int
    var imported = 0
    var updated = 0
    var skippedDuplicates = 0
    var skippedIgnored = 0
    var skippedManualSameDay = 0
    var skippedOwnSource = 0
    var rejected: [ImportRejectionDTO] = []

    init(received: Int) {
        self.received = received
    }
}
