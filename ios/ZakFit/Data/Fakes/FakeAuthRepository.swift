import Synchronization

#if DEBUG
// Faux dépôt d'authentification pour les tests et les aperçus : résultats réglables, appels comptés.
final class FakeAuthRepository: AuthRepository {
    static let fakeToken = "fake-token"

    private struct State {
        var registerResult: Result<UserProfile, AppError>
        var logInResult: Result<UserProfile, AppError>
        var registerCallCount = 0
        var logInCallCount = 0
        var logOutCallCount = 0
        var lastEmail: String?
    }

    private let state: Mutex<State>
    private let tokenStore: any TokenStore

    init(
        registerResult: Result<UserProfile, AppError> = .success(.sample),
        logInResult: Result<UserProfile, AppError> = .success(.sample),
        tokenStore: any TokenStore = InMemoryTokenStore()
    ) {
        self.state = Mutex(State(registerResult: registerResult, logInResult: logInResult))
        self.tokenStore = tokenStore
    }

    var registerCallCount: Int { state.withLock { $0.registerCallCount } }
    var logInCallCount: Int { state.withLock { $0.logInCallCount } }
    var logOutCallCount: Int { state.withLock { $0.logOutCallCount } }
    var lastEmail: String? { state.withLock { $0.lastEmail } }

    func setRegisterResult(_ result: Result<UserProfile, AppError>) {
        state.withLock { $0.registerResult = result }
    }

    func setLogInResult(_ result: Result<UserProfile, AppError>) {
        state.withLock { $0.logInResult = result }
    }

    func register(
        firstName: String,
        lastName: String,
        email: String,
        password: String,
        passwordConfirmation: String
    ) async throws -> UserProfile {
        let result = state.withLock { state in
            state.registerCallCount += 1
            state.lastEmail = email
            return state.registerResult
        }
        return try result.get()
    }

    func logIn(email: String, password: String) async throws -> UserProfile {
        let result = state.withLock { state in
            state.logInCallCount += 1
            state.lastEmail = email
            return state.logInResult
        }
        let profile = try result.get()
        do {
            try tokenStore.saveToken(Self.fakeToken)
        } catch {
            throw AppError.secureStorage
        }
        return profile
    }

    func logOut() throws {
        state.withLock { $0.logOutCallCount += 1 }
        do {
            try tokenStore.deleteToken()
        } catch {
            throw AppError.secureStorage
        }
    }
}
#endif
