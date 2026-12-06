import Foundation
import Vapor

/// UC21, RG37 : seule la valeur se modifie
struct UpdateActivityGoalDTO: Content {
    let targetValue: Int
}
