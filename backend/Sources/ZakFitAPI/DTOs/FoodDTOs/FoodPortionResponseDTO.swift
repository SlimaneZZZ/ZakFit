import Fluent
import Foundation
import Vapor

struct FoodPortionResponseDTO: Content {
    let id: UUID
    let labelFr: String
    let labelEn: String?
    let grams: Decimal
    let provenance: String?

    init(id: UUID, labelFr: String, labelEn: String?, grams: Decimal, provenance: String?) {
        self.id = id
        self.labelFr = labelFr
        self.labelEn = labelEn
        self.grams = grams
        self.provenance = provenance
    }

    init(_ portion: FoodPortion) throws {
        self.init(id: try portion.requireID(), labelFr: portion.labelFr, labelEn: portion.labelEn,
                  grams: portion.grams, provenance: portion.provenance)
    }

    // labelEn et provenance sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(labelFr, forKey: .labelFr)
        try c.encode(labelEn, forKey: .labelEn)
        try c.encode(grams, forKey: .grams)
        try c.encode(provenance, forKey: .provenance)
    }
}
