import Foundation
import Vapor

/// Une pesée (schéma WeighIn). Les pesées ignorées ne sont jamais renvoyées : le poids est toujours présent.
struct WeighInResponseDTO: Content {
    let id: UUID
    let weighedOn: LocalDate
    let weightKg: Decimal
    let source: DataSource
    let healthUUID: UUID?
    let createdAt: Date

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(weighedOn, forKey: .weighedOn)
        try c.encode(weightKg, forKey: .weightKg)
        try c.encode(source, forKey: .source)
        try c.encode(healthUUID, forKey: .healthUUID)
        try c.encode(createdAt, forKey: .createdAt)
    }
}
