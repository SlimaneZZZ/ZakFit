import Foundation
import Vapor

/// `name` renomme ; `items`, s'il est présent, remplace toutes les lignes
struct UpdateFavoriteMealDTO: Content {
    let name: String?
    let items: [LineInputDTO]?
}
