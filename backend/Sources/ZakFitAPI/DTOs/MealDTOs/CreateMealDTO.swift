import Foundation
import Vapor

struct CreateMealDTO: Content {
    let mealType: MealType
    let eatenOn: LocalDate
    let origin: MealOrigin
    let items: [LineInputDTO]
}
