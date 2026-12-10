import Foundation
import Testing
@testable import ZakFit

@MainActor
struct HealthConsentServiceTests {
    @Test func grantSendsVersionAndDecodesCreatedConsent() async throws {
        let json = """
        {"id":"9a7c1d2e-4b3f-4c8a-8e1d-2f3a4b5c6d7e","textVersion":"2026-11-v1","grantedAt":"2026-11-27T09:20:00Z","withdrawnAt":null}
        """
        let api = StubAPI(status: 201, json: json)
        let service = HealthConsentService(apiClient: api.client(keychain: StubAPI.keychain(token: "jwt")), sessionStore: api.session())
        let consent = try await service.grantConsent(textVersion: HealthConsent.currentTextVersion)

        #expect(consent.isActive)
        #expect(consent.textVersion == "2026-11-v1")
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/appios/health-consents")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt")
        let body = try request.jsonBody()
        #expect(body["textVersion"] as? String == "2026-11-v1")
        #expect(body["accepted"] as? Bool == true)
    }

    @Test func grantWhenAlreadyActiveThrowsConflict() async throws {
        let api = StubAPI(status: 409, json: Fixtures.errorJSON("Un consentement santé est déjà actif."))
        let service = HealthConsentService(apiClient: api.client(keychain: StubAPI.keychain(token: "jwt")), sessionStore: api.session())
        await #expect(throws: AppError.conflict(reason: .healthConsentAlreadyActive)) {
            try await service.grantConsent(textVersion: HealthConsent.currentTextVersion)
        }
    }

    @Test func fetchDecodesWithdrawnConsent() async throws {
        let json = """
        [{"id":"9a7c1d2e-4b3f-4c8a-8e1d-2f3a4b5c6d7e","textVersion":"2026-11-v1","grantedAt":"2026-11-27T09:20:00Z","withdrawnAt":"2026-11-28T10:00:00Z"}]
        """
        let api = StubAPI(status: 200, json: json)
        let consents = try await HealthConsentService(apiClient: api.client(keychain: StubAPI.keychain(token: "jwt")), sessionStore: api.session())
            .fetchConsents()
        #expect(consents.count == 1)
        #expect(consents.first?.isActive == false)
    }

}
