import Foundation

// Profil de santé (UC03, UC05). 409 → AppError.conflict(reason: .healthConsentRequired) sans consentement actif.
// Pendant la visite : le poids d'exemple, et toute écriture refusée.
struct HealthProfileService {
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

    func fetchHealthProfile() async throws -> HealthProfile {
        if await isGuest { return SampleData.current.healthProfile }
        let response: HealthProfileResponse = try await apiClient.request(path: "/appios/health-profile", conflictReason: .healthConsentRequired)
        return response.profile
    }

    func updateHealthProfile(_ changes: HealthProfileChanges) async throws -> HealthProfile {
        guard await !isGuest else { throw AppError.actionDenied }
        let response: HealthProfileResponse = try await apiClient.request(
            path: "/appios/health-profile",
            method: .patch,
            body: UpdateHealthProfileRequest(changes: changes),
            conflictReason: .healthConsentRequired
        )
        return response.profile
    }
}
