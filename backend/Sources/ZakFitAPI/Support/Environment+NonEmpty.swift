import Vapor

extension Environment {
    /// Valeur d'une variable d'environnement. Une ligne « DATABASE_TLS= » du .env donne une chaîne vide :
    /// on la traite comme une variable absente, pour que la valeur par défaut s'applique.
    static func nonEmpty(_ key: String) -> String? {
        guard let value = get(key)?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        return value
    }
}
