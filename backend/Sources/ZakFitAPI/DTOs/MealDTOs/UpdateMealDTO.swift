import Foundation
import Vapor

/// Remplace le type, le jour et la liste complète des lignes (RG25). L'origine ne change pas.
struct UpdateMealDTO: Content {
    let mealType: MealType
    let eatenOn: LocalDate
    let items: [LineInputDTO]
}
