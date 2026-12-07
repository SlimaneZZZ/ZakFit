// Garde le jeton de session, seule donnée que l'app conserve (06-architecture §3.3).
protocol TokenStore: Sendable {
    func readToken() throws -> String?
    // Remplace le jeton déjà enregistré.
    func saveToken(_ token: String) throws
    // Sans effet s'il n'y a pas de jeton.
    func deleteToken() throws
}
