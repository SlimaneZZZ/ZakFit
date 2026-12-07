protocol ProfileRepository: Sendable {
    // Sert aussi à vérifier la session au lancement : un 401 a déjà effacé le jeton.
    func fetchProfile() async throws -> UserProfile
}

struct APIProfileRepository: ProfileRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func fetchProfile() async throws -> UserProfile {
        let response: ProfileResponse = try await client.send(.profile())
        return response.profile
    }
}
