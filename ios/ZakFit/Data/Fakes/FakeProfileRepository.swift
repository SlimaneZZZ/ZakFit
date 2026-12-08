import Synchronization

#if DEBUG
// Faux dépôt du profil pour les tests et les aperçus.
final class FakeProfileRepository: ProfileRepository {
    private struct State {
        var result: Result<UserProfile, AppError>
        var fetchCallCount = 0
        var deleteCallCount = 0
        var timeZoneUpdates: [String] = []
        var passwordChanges = 0
        var isDeleted = false
    }

    // Mot de passe accepté par la suppression et le changement de mot de passe du faux.
    static let password = "zakfit-test-1"

    private let state: Mutex<State>

    init(result: Result<UserProfile, AppError> = .success(.sample)) {
        self.state = Mutex(State(result: result))
    }

    var fetchCallCount: Int { state.withLock { $0.fetchCallCount } }

    func setResult(_ result: Result<UserProfile, AppError>) {
        state.withLock { $0.result = result }
    }

    var deleteCallCount: Int { state.withLock { $0.deleteCallCount } }
    var timeZoneUpdates: [String] { state.withLock { $0.timeZoneUpdates } }
    var passwordChanges: Int { state.withLock { $0.passwordChanges } }

    func fetchProfile() async throws -> UserProfile {
        let result = state.withLock { state in
            state.fetchCallCount += 1
            // Compte supprimé : l'ancien jeton répond 401, comme l'API.
            return state.isDeleted ? .failure(.unauthorized) : state.result
        }
        return try result.get()
    }

    func updateProfile(firstName: String?, lastName: String?, email: String?) async throws -> UserProfile {
        try state.withLock { state in
            let current = try state.result.get()
            let updated = current.replacing(
                firstName: firstName ?? current.firstName,
                lastName: lastName ?? current.lastName,
                email: email ?? current.email
            )
            state.result = .success(updated)
            return updated
        }
    }

    func changePassword(current: String, new: String, confirmation: String) async throws {
        try state.withLock { state in
            guard current == Self.password, new == confirmation, new.count >= 8 else { throw AppError.validation(reason: nil) }
            state.passwordChanges += 1
        }
    }

    func updateTimeZone(_ identifier: String) async throws -> UserProfile {
        try state.withLock { state in
            state.timeZoneUpdates.append(identifier)
            let updated = try state.result.get().replacing(timeZone: identifier)
            state.result = .success(updated)
            return updated
        }
    }

    func deleteAccount(password: String) async throws {
        try state.withLock { state in
            state.deleteCallCount += 1
            guard password == Self.password else { throw AppError.validation(reason: nil) }
            state.isDeleted = true
        }
    }
}
#endif
