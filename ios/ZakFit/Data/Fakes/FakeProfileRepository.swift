import Synchronization

#if DEBUG
// Faux dépôt du profil pour les tests et les aperçus.
final class FakeProfileRepository: ProfileRepository {
    private struct State {
        var result: Result<UserProfile, AppError>
        var fetchCallCount = 0
    }

    private let state: Mutex<State>

    init(result: Result<UserProfile, AppError> = .success(.sample)) {
        self.state = Mutex(State(result: result))
    }

    var fetchCallCount: Int { state.withLock { $0.fetchCallCount } }

    func setResult(_ result: Result<UserProfile, AppError>) {
        state.withLock { $0.result = result }
    }

    func fetchProfile() async throws -> UserProfile {
        let result = state.withLock { state in
            state.fetchCallCount += 1
            return state.result
        }
        return try result.get()
    }
}
#endif
