import Foundation
import Vapor

struct FoodGroupResponseDTO: Content {
    let id: UUID
    let ciqualGroupCode: String
    let nameFr: String
    let nameEn: String
}
