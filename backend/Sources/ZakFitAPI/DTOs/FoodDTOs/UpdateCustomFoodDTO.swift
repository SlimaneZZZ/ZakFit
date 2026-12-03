import Foundation
import Vapor

/// Champs absents inchangés ; null efface une valeur facultative ; `allergenIDs` remplace la liste.
/// Les contrôles de RG18 et RG21 portent sur l'état final.
struct UpdateCustomFoodDTO: Content {
    let nameFr: Patch<String>
    let nameEn: Patch<String>
    let kcal100g: Patch<Decimal>
    let protein100g: Patch<Decimal>
    let carbs100g: Patch<Decimal>
    let fat100g: Patch<Decimal>
    let fiber100g: Patch<Decimal>
    let alcohol100g: Patch<Decimal>
    let foodGroupID: Patch<UUID>
    let containsMeat: Patch<Bool>
    let containsPork: Patch<Bool>
    let containsAnimalProduct: Patch<Bool>
    let containsAlcohol: Patch<Bool>
    let labelsVerified: Patch<Bool>
    let allergenIDs: Patch<[UUID]>
    /// Aucun champ connu dans le corps
    let isEmpty: Bool

    enum CodingKeys: String, CodingKey {
        case nameFr, nameEn, kcal100g, protein100g, carbs100g, fat100g, fiber100g, alcohol100g, foodGroupID
        case containsMeat, containsPork, containsAnimalProduct, containsAlcohol, labelsVerified, allergenIDs
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nameFr = try c.decodePatch(String.self, forKey: .nameFr)
        nameEn = try c.decodePatch(String.self, forKey: .nameEn)
        kcal100g = try c.decodePatch(Decimal.self, forKey: .kcal100g)
        protein100g = try c.decodePatch(Decimal.self, forKey: .protein100g)
        carbs100g = try c.decodePatch(Decimal.self, forKey: .carbs100g)
        fat100g = try c.decodePatch(Decimal.self, forKey: .fat100g)
        fiber100g = try c.decodePatch(Decimal.self, forKey: .fiber100g)
        alcohol100g = try c.decodePatch(Decimal.self, forKey: .alcohol100g)
        foodGroupID = try c.decodePatch(UUID.self, forKey: .foodGroupID)
        containsMeat = try c.decodePatch(Bool.self, forKey: .containsMeat)
        containsPork = try c.decodePatch(Bool.self, forKey: .containsPork)
        containsAnimalProduct = try c.decodePatch(Bool.self, forKey: .containsAnimalProduct)
        containsAlcohol = try c.decodePatch(Bool.self, forKey: .containsAlcohol)
        labelsVerified = try c.decodePatch(Bool.self, forKey: .labelsVerified)
        allergenIDs = try c.decodePatch([UUID].self, forKey: .allergenIDs)
        isEmpty = c.allKeys.isEmpty
    }

    // Requête seulement : jamais encodé
    func encode(to encoder: any Encoder) throws {}
}

extension Patch {
    /// Valeur d'un champ obligatoire : absent garde la valeur actuelle, null est refusé
    func required(_ current: Value, field: String) throws -> Value {
        switch self {
        case .absent: current
        case .null: throw FoodsError.nullField(field)
        case .value(let v): v
        }
    }
}
