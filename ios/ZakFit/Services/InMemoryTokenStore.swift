import Synchronization

#if DEBUG
// Faux magasin de jeton pour les tests et les aperçus. `failure` simule un Trousseau en panne.
final class InMemoryTokenStore: TokenStore {
    private let token: Mutex<String?>
    private let failure: Mutex<KeychainError?>

    init(token: String? = nil) {
        self.token = Mutex(token)
        self.failure = Mutex(nil)
    }

    func failNextCalls(with error: KeychainError?) {
        failure.withLock { $0 = error }
    }

    func readToken() throws -> String? {
        try throwIfFailing()
        return token.withLock { $0 }
    }

    func saveToken(_ newToken: String) throws {
        try throwIfFailing()
        token.withLock { $0 = newToken }
    }

    func deleteToken() throws {
        try throwIfFailing()
        token.withLock { $0 = nil }
    }

    private func throwIfFailing() throws {
        if let error = failure.withLock({ $0 }) { throw error }
    }
}
#endif
