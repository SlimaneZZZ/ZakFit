protocol HealthConsentRepository: Sendable {
    // Du plus récent au plus ancien.
    func fetchConsents() async throws -> [HealthConsent]
    // 409 → AppError.conflict(reason: .healthConsentAlreadyActive) si un consentement est déjà actif.
    func grantConsent(textVersion: String) async throws -> HealthConsent
}

struct APIHealthConsentRepository: HealthConsentRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func fetchConsents() async throws -> [HealthConsent] {
        let response: [HealthConsentResponse] = try await client.send(.healthConsents())
        return response.map(\.consent)
    }

    func grantConsent(textVersion: String) async throws -> HealthConsent {
        let body = GrantHealthConsentRequest(textVersion: textVersion, accepted: true)
        let response: HealthConsentResponse = try await client.send(.grantHealthConsent(body))
        return response.consent
    }
}
