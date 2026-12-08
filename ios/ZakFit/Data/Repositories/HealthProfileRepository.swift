import Foundation

// Profil de santé (UC03, UC05). 409 → AppError.conflict(reason: .healthConsentRequired) sans consentement actif.
protocol HealthProfileRepository: Sendable {
    func fetchHealthProfile() async throws -> HealthProfile
    func updateHealthProfile(_ changes: HealthProfileChanges) async throws -> HealthProfile
}

struct APIHealthProfileRepository: HealthProfileRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func fetchHealthProfile() async throws -> HealthProfile {
        let response: HealthProfileResponse = try await client.send(.healthProfile())
        return response.profile
    }

    func updateHealthProfile(_ changes: HealthProfileChanges) async throws -> HealthProfile {
        let response: HealthProfileResponse = try await client.send(.updateHealthProfile(UpdateHealthProfileRequest(changes: changes)))
        return response.profile
    }
}
