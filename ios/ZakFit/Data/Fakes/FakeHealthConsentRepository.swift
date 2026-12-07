import Foundation
import Synchronization

#if DEBUG
// Faux dépôt du consentement : un seul consentement actif à la fois, comme l'API (409 sinon).
final class FakeHealthConsentRepository: HealthConsentRepository {
    private struct State {
        var consents: [HealthConsent]
        var failure: AppError?
        var grantCallCount = 0
    }

    private let state: Mutex<State>
    private let clock: any Clock

    init(consents: [HealthConsent] = [], failure: AppError? = nil, clock: any Clock = SystemClock()) {
        self.state = Mutex(State(consents: consents, failure: failure))
        self.clock = clock
    }

    var grantCallCount: Int { state.withLock { $0.grantCallCount } }

    func setFailure(_ failure: AppError?) {
        state.withLock { $0.failure = failure }
    }

    func fetchConsents() async throws -> [HealthConsent] {
        let (consents, failure) = state.withLock { ($0.consents, $0.failure) }
        if let failure { throw failure }
        return consents
    }

    func grantConsent(textVersion: String) async throws -> HealthConsent {
        let now = clock.now()
        let result: Result<HealthConsent, AppError> = state.withLock { state in
            state.grantCallCount += 1
            if let failure = state.failure { return .failure(failure) }
            if state.consents.contains(where: \.isActive) {
                return .failure(.conflict(reason: .healthConsentAlreadyActive))
            }
            let consent = HealthConsent(id: UUID(), textVersion: textVersion, grantedAt: now, withdrawnAt: nil)
            state.consents.insert(consent, at: 0)
            return .success(consent)
        }
        return try result.get()
    }
}
#endif
