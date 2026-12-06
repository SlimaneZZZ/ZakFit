import Foundation
import Vapor

/// Mode, valeur saisie et macros de l'objectif (schéma SaveCalorieGoalRequest). Les invariants du schéma
/// (`manualKcal` selon le mode, grammes si `macrosCustom`) sont contrôlés par GoalService, avec un message en français.
struct SaveCalorieGoalDTO: Content {
    let mode: CalorieGoalMode
    /// Absent ou null : vide
    let manualKcal: Int?
    let macrosCustom: Bool
    let proteinGTarget: Int?
    let carbsGTarget: Int?
    let fatGTarget: Int?
}
