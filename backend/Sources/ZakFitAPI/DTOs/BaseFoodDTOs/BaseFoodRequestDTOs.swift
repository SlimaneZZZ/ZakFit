import Foundation
import Vapor

/// Aliment de base créé par un administrateur (UC34). Mêmes champs qu'un aliment personnalisé ; le nom anglais et le
/// groupe sont obligatoires, contrôlés par FoodService pour répondre en français. `ciqualCode` reste vide.
struct CreateBaseFoodDTO: Content {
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

/// Champs absents inchangés ; null efface une valeur facultative ; `allergenIDs` remplace la liste ;
/// `isArchived` archive ou désarchive. Les contrôles de RG18 et RG21 portent sur l'état final.
struct UpdateBaseFoodDTO: Content {
    let values: UpdateCustomFoodDTO
    let isArchived: Patch<Bool>
    /// Aucun champ connu dans le corps
    let isEmpty: Bool

    enum CodingKeys: String, CodingKey {
        case isArchived
    }

    init(from decoder: any Decoder) throws {
        values = try UpdateCustomFoodDTO(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isArchived = try c.decodePatch(Bool.self, forKey: .isArchived)
        isEmpty = values.isEmpty && c.allKeys.isEmpty
    }

    // Requête seulement : jamais encodé
    func encode(to encoder: any Encoder) throws {}
}
