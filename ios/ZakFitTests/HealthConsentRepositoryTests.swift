import Foundation
import Testing
@testable import ZakFit

struct HealthConsentRepositoryTests {
    @Test func grantSendsVersionAndDecodesCreatedConsent() async throws {
        let json = """
        {"id":"9a7c1d2e-4b3f-4c8a-8e1d-2f3a4b5c6d7e","textVersion":"2026-11-v1","grantedAt":"2026-11-27T09:20:00Z","withdrawnAt":null}
        """
        let api = StubAPI(status: 201, json: json)
        let repository = APIHealthConsentRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
        let consent = try await repository.grantConsent(textVersion: HealthConsent.currentTextVersion)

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
        let repository = APIHealthConsentRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
        await #expect(throws: AppError.conflict(reason: .healthConsentAlreadyActive)) {
            try await repository.grantConsent(textVersion: HealthConsent.currentTextVersion)
        }
    }

    @Test func fetchDecodesWithdrawnConsent() async throws {
        let json = """
        [{"id":"9a7c1d2e-4b3f-4c8a-8e1d-2f3a4b5c6d7e","textVersion":"2026-11-v1","grantedAt":"2026-11-27T09:20:00Z","withdrawnAt":"2026-11-28T10:00:00Z"}]
        """
        let api = StubAPI(status: 200, json: json)
        let consents = try await APIHealthConsentRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
            .fetchConsents()
        #expect(consents.count == 1)
        #expect(consents.first?.isActive == false)
    }

    @Test func fakeRefusesSecondActiveConsent() async throws {
        let clock = FixedClock(instant: Date(timeIntervalSince1970: 1_796_375_700))
        let repository = FakeHealthConsentRepository(clock: clock)
        let consent = try await repository.grantConsent(textVersion: HealthConsent.currentTextVersion)
        #expect(consent.grantedAt == clock.instant)
        await #expect(throws: AppError.conflict(reason: .healthConsentAlreadyActive)) {
            try await repository.grantConsent(textVersion: HealthConsent.currentTextVersion)
        }
    }
}
