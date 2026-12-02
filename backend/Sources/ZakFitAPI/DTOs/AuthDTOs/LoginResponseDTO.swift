import Foundation
import Vapor

struct LoginResponseDTO: Content {
    let token: String
    let expiresAt: Date
    let user: ProfileResponseDTO
}
