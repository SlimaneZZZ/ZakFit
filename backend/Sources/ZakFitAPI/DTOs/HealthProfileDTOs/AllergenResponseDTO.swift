import Foundation
import Vapor

struct AllergenResponseDTO: Content {
    let id: UUID
    let code: String
    let nameFr: String
    let nameEn: String
}
