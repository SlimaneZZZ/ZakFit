import Foundation
import Vapor

/// Aliment personnalisé (UC13). Étiquettes absentes : fausses. Aucune valeur nutritionnelle n'a de défaut.
struct CreateCustomFoodDTO: Content {
    let nameFr: String
    let nameEn: String?
    let kcal100g: Decimal
    let protein100g: Decimal
    let carbs100g: Decimal
    let fat100g: Decimal
    let fiber100g: Decimal?
    let alcohol100g: Decimal?
    let foodGroupID: UUID?
    let containsMeat: Bool?
    let containsPork: Bool?
    let containsAnimalProduct: Bool?
    let containsAlcohol: Bool?
    let labelsVerified: Bool?
    let allergenIDs: [UUID]?
    let portions: [CreateFoodPortionDTO]?
}
