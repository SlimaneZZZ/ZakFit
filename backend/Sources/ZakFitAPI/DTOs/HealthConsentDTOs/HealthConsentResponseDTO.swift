import Fluent
import Foundation
import Vapor

struct HealthConsentResponseDTO: Content {
    let id: UUID
    let textVersion: String
    let grantedAt: Date
    let withdrawnAt: Date?

    init(_ consent: HealthConsent) throws {
        self.id = try consent.requireID()
        self.textVersion = consent.textVersion
        self.grantedAt = consent.grantedAt
        self.withdrawnAt = consent.withdrawnAt
    }

    // withdrawnAt est toujours présent dans le JSON, à null s'il n'y a pas de retrait (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(textVersion, forKey: .textVersion)
        try c.encode(grantedAt, forKey: .grantedAt)
        try c.encode(withdrawnAt, forKey: .withdrawnAt)
    }
}
