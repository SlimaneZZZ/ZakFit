import Foundation
import Security
import Testing
@testable import ZakFit

// Changement de mot de passe avec révocation des anciens jetons (RG08, décision du 09/12) :
// l'API renvoie un nouveau jeton, que le dépôt enregistre à la place de l'ancien, sans déconnecter.

// Magasin dont seule l'écriture échoue : la requête part avec l'ancien jeton, l'enregistrement du nouveau rate.
private final class SaveFailingTokenStore: TokenStore {
    private let inner: InMemoryTokenStore

    init(token: String) {
        self.inner = InMemoryTokenStore(token: token)
    }

    func readToken() throws -> String? { try inner.readToken() }
    func saveToken(_ token: String) throws { throw KeychainError(status: errSecInteractionNotAllowed) }
    func deleteToken() throws { try inner.deleteToken() }
}

struct PasswordChangeRepositoryTests {
    private func change(_ repository: APIProfileRepository) async throws {
        try await repository.changePassword(current: "ZakFit2026", new: "Muscu2027", confirmation: "Muscu2027")
    }

    @Test func successSavesTheNewTokenInPlaceOfTheOldOne() async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: "2026-12-16T10:00:00Z"))
        let tokenStore = InMemoryTokenStore(token: "old-jwt")
        try await change(APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore))

        #expect(try tokenStore.readToken() == "jwt-from-api")
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.path() == "/appios/profile/password")
        // La requête part avec l'ancien jeton, encore valable à cet instant
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer old-jwt")
        let body = try request.jsonBody()
        #expect(body["currentPassword"] as? String == "ZakFit2026")
        #expect(body["newPassword"] as? String == "Muscu2027")
        #expect(body["newPasswordConfirmation"] as? String == "Muscu2027")
    }

    @Test func nextRequestUsesTheNewToken() async throws {
        let api = StubAPI { request in
            if request.url?.path() == "/appios/profile/password" {
                return (200, Data(Fixtures.loginJSON(expiresAt: "2026-12-16T10:00:00Z").utf8))
            }
            return (200, Data(Fixtures.profileJSON().utf8))
        }
        let tokenStore = InMemoryTokenStore(token: "old-jwt")
        let repository = APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore)
        try await change(repository)
        _ = try await repository.fetchProfile()

        #expect(api.requests.count == 2)
        #expect(api.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer jwt-from-api")
    }

    @Test func refusedChangeKeepsTheToken() async throws {
        let api = StubAPI(status: 400, json: Fixtures.errorJSON("Le mot de passe est incorrect."))
        let tokenStore = InMemoryTokenStore(token: "old-jwt")
        await #expect(throws: AppError.validation(reason: "Le mot de passe est incorrect.")) {
            try await change(APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore))
        }
        #expect(try tokenStore.readToken() == "old-jwt")
    }

    @Test func keychainFailureOnTheNewTokenIsReported() async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: "2026-12-16T10:00:00Z"))
        let tokenStore = SaveFailingTokenStore(token: "old-jwt")
        await #expect(throws: AppError.secureStorage) {
            try await change(APIProfileRepository(client: api.client(tokenStore: tokenStore), tokenStore: tokenStore))
        }
    }
}

@MainActor
struct PasswordChangeViewModelTests {
    // Chaîne réelle (APIClient) : après le changement, la session reste ouverte avec le nouveau jeton.
    @Test func changeKeepsTheSessionWithTheNewToken() async throws {
        let api = StubAPI(status: 200, json: Fixtures.loginJSON(expiresAt: "2026-12-16T10:00:00Z"))
        let tokenStore = InMemoryTokenStore(token: "old-jwt")
        let client = api.client(tokenStore: tokenStore)
        let repository = APIProfileRepository(client: client, tokenStore: tokenStore)
        let session = SessionStore(
            tokenStore: tokenStore,
            authRepository: APIAuthRepository(client: client, tokenStore: tokenStore),
            profileRepository: repository,
            initialState: .signedIn(.sample)
        )
        let viewModel = AccountFormViewModel(repository: repository, session: session)
        viewModel.currentPassword = "ZakFit2026"
        viewModel.newPassword = "Muscu2027"
        viewModel.confirmation = "Muscu2027"
        await viewModel.changePassword()

        #expect(try tokenStore.readToken() == "jwt-from-api")
        #expect(session.state == .signedIn(.sample))
        #expect(viewModel.savedMessage != nil)
        #expect(viewModel.passwordError == nil)
        #expect(viewModel.currentPassword.isEmpty && viewModel.newPassword.isEmpty && viewModel.confirmation.isEmpty)
    }

    // Le faux suit le même contrat : un nouveau jeton à chaque changement réussi, rien sur un refus.
    @Test func fakeRepositorySavesANewTokenOnSuccessOnly() async throws {
        let tokenStore = InMemoryTokenStore(token: FakeAuthRepository.fakeToken)
        let profiles = FakeProfileRepository(tokenStore: tokenStore)
        await #expect(throws: AppError.validation(reason: nil)) {
            try await profiles.changePassword(current: "faux", new: "Muscu2027", confirmation: "Muscu2027")
        }
        #expect(try tokenStore.readToken() == FakeAuthRepository.fakeToken)
        try await profiles.changePassword(current: FakeProfileRepository.password, new: "Muscu2027", confirmation: "Muscu2027")
        #expect(try tokenStore.readToken() == FakeProfileRepository.tokenAfterPasswordChange(1))
        #expect(profiles.passwordChanges == 1)
    }
}
