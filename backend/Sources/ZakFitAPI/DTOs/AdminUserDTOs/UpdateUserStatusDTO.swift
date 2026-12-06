import Foundation
import Vapor

/// Bloquer, suspendre ou réactiver un compte (UC32, RG06). `blockedUntil` : seulement avec `blocked`, instant futur.
struct UpdateUserStatusDTO: Content {
    let status: UserStatus
    let blockedUntil: Date?
}
