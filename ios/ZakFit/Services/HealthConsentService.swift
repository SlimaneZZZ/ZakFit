import Foundation

// Consentement santé (RG10, RG11). Pendant la visite : aucun consentement enregistré, et toute écriture refusée.
struct HealthConsentService {
    private let apiClient: APIClient
    private let sessionStore: SessionStore?

    init(apiClient: APIClient, sessionStore: SessionStore? = nil) {
        self.apiClient = apiClient
        self.sessionStore = sessionStore
    }

    // Sans session (aperçus SwiftUI), le Service se comporte comme pendant la visite.
    private var isGuest: Bool {
        get async { await sessionStore?.isGuest ?? true }
    }

    // Du plus récent au plus ancien.
    func fetchConsents() async throws -> [HealthConsent] {
        if await isGuest { return [] }
        let response: [HealthConsentResponse] = try await apiClient.request(path: "/appios/health-consents")
        return response.map(\.consent)
    }

    // 409 → AppError.conflict(reason: .healthConsentAlreadyActive) si un consentement est déjà actif.
    func grantConsent(textVersion: String) async throws -> HealthConsent {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = GrantHealthConsentRequest(textVersion: textVersion, accepted: true)
        let response: HealthConsentResponse = try await apiClient.request(
            path: "/appios/health-consents",
            method: .post,
            body: body,
            conflictReason: .healthConsentAlreadyActive
        )
        return response.consent
    }

    // Retrait (RG11) : les données de santé sont effacées, l'objectif passe en saisi. 409 → .noActiveHealthConsent.
    func withdrawConsent() async throws -> ConsentWithdrawal {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: WithdrawHealthConsentResponse = try await apiClient.request(
            path: "/appios/health-consents/withdraw",
            method: .patch,
            conflictReason: .noActiveHealthConsent
        )
        return response.withdrawal
    }
}
