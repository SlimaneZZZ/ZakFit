import Foundation
import Vapor

// Lecture des paramètres de chemin et de requête, avec des messages d'erreur en français (400)
extension Request {
    /// Identifiant de chemin : un texte qui n'est pas un UUID répond 400
    func uuidParameter(_ name: String) throws -> UUID {
        guard let id = parameters.get(name, as: UUID.self) else { throw RequestError.invalidID(name) }
        return id
    }

    /// Paramètre de requête brut, nil s'il est absent ou vide
    func queryText(_ name: String) -> String? {
        guard let value = query[String.self, at: name], !value.isEmpty else { return nil }
        return value
    }

    func queryBool(_ name: String, default value: Bool) throws -> Bool {
        guard let text = queryText(name) else { return value }
        switch text {
        case "true": return true
        case "false": return false
        default: throw RequestError.invalidBoolean(name)
        }
    }

    func queryLocalDate(_ name: String) throws -> LocalDate? {
        guard let text = queryText(name) else { return nil }
        guard let day = LocalDate(text) else { throw RequestError.invalidDate(name) }
        return day
    }

    /// Nombre décimal positif ou nul
    func queryDecimal(_ name: String) throws -> Decimal? {
        guard let text = queryText(name) else { return nil }
        guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), value >= 0 else {
            throw RequestError.invalidNumber(name)
        }
        return value
    }

    /// Pagination au format de Vapor : `page` de 1 à 1 000 000 (borne qui évite un débordement du décalage), `per` de 1 à 100 (10 par défaut)
    func pageRequest() throws -> (page: Int, per: Int) {
        var page = 1
        var per = 10
        if let text = queryText("page") {
            guard let value = Int(text), (1...1_000_000).contains(value) else { throw RequestError.invalidPage }
            page = value
        }
        if let text = queryText("per") {
            guard let value = Int(text), (1...100).contains(value) else { throw RequestError.invalidPer }
            per = value
        }
        return (page, per)
    }
}
