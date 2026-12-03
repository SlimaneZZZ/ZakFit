import Foundation
import Vapor

struct CreateFavoriteMealDTO: Content {
    let name: String
    let items: [LineInputDTO]
}
