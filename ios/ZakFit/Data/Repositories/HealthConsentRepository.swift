protocol HealthConsentRepository: Sendable {
    // Du plus récent au plus ancien.
    func fetchConsents() async throws -> [HealthConsent]
    // 409 → AppError.conflict(reason: .healthConsentAlreadyActive) si un consentement est déjà actif.
    func grantConsent(textVersion: String) async throws -> HealthConsent
    // Retrait (RG11) : les données de santé sont effacées, l'objectif passe en saisi. 409 → .noActiveHealthConsent.
    func withdrawConsent() async throws -> ConsentWithdrawal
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

    func withdrawConsent() async throws -> ConsentWithdrawal {
        let response: WithdrawHealthConsentResponse = try await client.send(.withdrawHealthConsent())
        return response.withdrawal
    }
}
