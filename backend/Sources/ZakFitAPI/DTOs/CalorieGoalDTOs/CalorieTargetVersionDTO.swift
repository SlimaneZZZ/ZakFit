import Foundation
import Vapor

/// Version datée et figée de la cible (schéma CalorieTargetVersion, RG52)
struct CalorieTargetVersionDTO: Content, Equatable {
    let id: UUID
    let effectiveFrom: LocalDate
    let kcalTarget: Int
    let proteinGTarget: Int
    let carbsGTarget: Int
    let fatGTarget: Int
    let mode: CalorieGoalMode
}
