import Foundation
import Synchronization

#if DEBUG
// Faux dépôt du consentement : un seul consentement actif à la fois, comme l'API (409 sinon).
final class FakeHealthConsentRepository: HealthConsentRepository {
    private struct State {
        var consents: [HealthConsent]
        var failure: AppError?
        var grantCallCount = 0
        var withdrawCallCount = 0
    }

    private let state: Mutex<State>
    private let clock: any Clock
    // Appelé après un retrait réussi (les autres faux voient le consentement retiré).
    private let onWithdraw: @Sendable () -> Void
    // Appelé après un accord enregistré.
    private let onGrant: @Sendable () -> Void

    init(
        consents: [HealthConsent] = [],
        failure: AppError? = nil,
        clock: any Clock = SystemClock(),
        onWithdraw: @escaping @Sendable () -> Void = {},
        onGrant: @escaping @Sendable () -> Void = {}
    ) {
        self.onGrant = onGrant
        self.state = Mutex(State(consents: consents, failure: failure))
        self.clock = clock
        self.onWithdraw = onWithdraw
    }

    var grantCallCount: Int { state.withLock { $0.grantCallCount } }
    var withdrawCallCount: Int { state.withLock { $0.withdrawCallCount } }

    // Retrait : le consentement actif reçoit sa date de retrait, l'objectif passe en saisi (RG11).
    func withdrawConsent() async throws -> ConsentWithdrawal {
        let now = clock.now()
        let result: Result<ConsentWithdrawal, AppError> = state.withLock { state in
            state.withdrawCallCount += 1
            if let failure = state.failure { return .failure(failure) }
            guard let index = state.consents.firstIndex(where: \.isActive) else {
                return .failure(.conflict(reason: .noActiveHealthConsent))
            }
            let active = state.consents[index]
            state.consents[index] = HealthConsent(id: active.id, textVersion: active.textVersion, grantedAt: active.grantedAt, withdrawnAt: now)
            return .success(ConsentWithdrawal(calorieGoalMode: .manual, manualKcal: nil))
        }
        let withdrawal = try result.get()
        onWithdraw()
        return withdrawal
    }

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
        let consent = try result.get()
        onGrant()
        return consent
    }
}
#endif
