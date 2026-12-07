import Foundation
import Synchronization
@testable import ZakFit

// Réponses retenues jusqu'à ce que le test les libère, dans l'ordre des appels : on peut ainsi
// déconnecter ou reconnecter pendant qu'une requête est en route.
final class Gate<Value: Sendable>: Sendable {
    private struct State {
        var waiting: [CheckedContinuation<Result<Value, AppError>, Never>] = []
        var ready: [Result<Value, AppError>] = []
    }

    private let state = Mutex(State())

    func respond(_ result: Result<Value, AppError>) {
        let continuation = state.withLock { state in
            if state.waiting.isEmpty {
                state.ready.append(result)
                return nil as CheckedContinuation<Result<Value, AppError>, Never>?
            }
            return state.waiting.removeFirst()
        }
        continuation?.resume(returning: result)
    }

    func wait() async throws -> Value {
        let result = await withCheckedContinuation { continuation in
            let ready = state.withLock { state in
                if state.ready.isEmpty {
                    state.waiting.append(continuation)
                    return nil as Result<Value, AppError>?
                }
                return state.ready.removeFirst()
            }
            if let ready { continuation.resume(returning: ready) }
        }
        return try result.get()
    }
}

final class GatedProfileRepository: ProfileRepository, Sendable {
    private let gate = Gate<UserProfile>()

    func respond(_ result: Result<UserProfile, AppError>) {
        gate.respond(result)
    }

    func fetchProfile() async throws -> UserProfile {
        try await gate.wait()
    }
}

final class GatedHealthConsentRepository: HealthConsentRepository, Sendable {
    private let gate = Gate<HealthConsent>()

    func respond(_ result: Result<HealthConsent, AppError>) {
        gate.respond(result)
    }

    func fetchConsents() async throws -> [HealthConsent] { [] }

    func grantConsent(textVersion: String) async throws -> HealthConsent {
        try await gate.wait()
    }
}

// Laisse une tâche lancée atteindre son premier point d'attente.
func letTaskStart() async {
    for _ in 0..<20 { await Task.yield() }
}
