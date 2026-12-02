import Foundation
import Vapor

/// Un champ d'une requête PATCH : absent (inchangé), null (effacé) ou une valeur
enum Patch<Value: Sendable>: Sendable {
    case absent
    case null
    case value(Value)

    /// La valeur finale, à partir de la valeur actuelle
    func applied(to current: Value?) -> Value? {
        switch self {
        case .absent: current
        case .null: nil
        case .value(let v): v
        }
    }
}

extension KeyedDecodingContainer {
    func decodePatch<T: Decodable & Sendable>(_ type: T.Type, forKey key: Key) throws -> Patch<T> {
        guard contains(key) else { return .absent }
        if try decodeNil(forKey: key) { return .null }
        return .value(try decode(T.self, forKey: key))
    }
}

/// Champs absents inchangés, null efface une valeur facultative. Contrôles RG12 à RG17 sur l'état final.
struct UpdateHealthProfileDTO: Content {
    let birthYear: Patch<Int>
    let sex: Patch<Sex>
    let heightCm: Patch<Int>
    let activityLevel: Patch<ActivityLevel>
    let goalOrientation: Patch<GoalOrientation>
    let meatPreference: Patch<MeatPreference>
    let isVegetarian: Bool?
    let isVegan: Bool?
    let allergenIDs: [UUID]?
    /// Aucun champ connu dans le corps
    let isEmpty: Bool

    enum CodingKeys: String, CodingKey {
        case birthYear, sex, heightCm, activityLevel, goalOrientation, meatPreference, isVegetarian, isVegan, allergenIDs
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        birthYear = try c.decodePatch(Int.self, forKey: .birthYear)
        sex = try c.decodePatch(Sex.self, forKey: .sex)
        heightCm = try c.decodePatch(Int.self, forKey: .heightCm)
        activityLevel = try c.decodePatch(ActivityLevel.self, forKey: .activityLevel)
        goalOrientation = try c.decodePatch(GoalOrientation.self, forKey: .goalOrientation)
        meatPreference = try c.decodePatch(MeatPreference.self, forKey: .meatPreference)
        isVegetarian = try c.decodeIfPresent(Bool.self, forKey: .isVegetarian)
        isVegan = try c.decodeIfPresent(Bool.self, forKey: .isVegan)
        allergenIDs = try c.decodeIfPresent([UUID].self, forKey: .allergenIDs)
        isEmpty = c.allKeys.isEmpty
    }

    // Requête seulement : jamais encodé
    func encode(to encoder: any Encoder) throws {}
}
