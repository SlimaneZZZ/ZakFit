import Foundation

// Corps de POST /appios/health-consents. `accepted` vaut toujours true (RG10).
struct GrantHealthConsentRequest: Encodable, Sendable {
    let textVersion: String
    let accepted: Bool
}

struct HealthConsentResponse: Decodable, Sendable {
    let id: UUID
    let textVersion: String
    let grantedAt: Date
    let withdrawnAt: Date?

    var consent: HealthConsent {
        HealthConsent(id: id, textVersion: textVersion, grantedAt: grantedAt, withdrawnAt: withdrawnAt)
    }
}
