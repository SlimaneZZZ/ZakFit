import Foundation

// Tableau de bord du jour (lot D du 09/12, UC23). Lecture seule.
extension APIRequest {
    // Sans `date`, l'API prend aujourd'hui dans le fuseau du profil. Un jour futur répond 400.
    static func dashboard(date: LocalDate? = nil) -> APIRequest {
        let query = date.map { [URLQueryItem(name: "date", value: $0.description)] } ?? []
        return APIRequest(method: .get, path: "/appios/dashboard", query: query, access: .authenticated)
    }
}
