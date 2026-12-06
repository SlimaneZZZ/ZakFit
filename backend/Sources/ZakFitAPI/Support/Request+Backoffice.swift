import Foundation
import Vapor

// Paramètres de requête communs aux listes du back-office (400 avec un message en français)
extension Request {
    /// Identifiant facultatif : un texte qui n'est pas un UUID répond 400
    func queryUUID(_ name: String) throws -> UUID? {
        guard let raw = queryText(name) else { return nil }
        guard let id = UUID(uuidString: raw) else { throw RequestError.invalidID(name) }
        return id
    }

    /// `lang` : fr (par défaut) ou en
    func queryLang() throws -> FoodSearch.Lang {
        guard let raw = queryText("lang") else { return .fr }
        guard let lang = FoodSearch.Lang(rawValue: raw) else { throw RequestError.invalidLang }
        return lang
    }

    /// `archived` : false (par défaut), true ou all
    func queryArchived() throws -> ArchivedFilter {
        guard let raw = queryText("archived") else { return .active }
        guard let filter = ArchivedFilter(rawValue: raw) else { throw AdminError.invalidArchived }
        return filter
    }

    /// Texte recherché, sans les espaces autour ; vide : pas de recherche ; hors de `lengths` : `error`
    func querySearch(_ lengths: ClosedRange<Int>, error: any Error) throws -> String? {
        guard let text = queryText("search")?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        guard lengths.contains(text.count) else { throw error }
        return text
    }
}
