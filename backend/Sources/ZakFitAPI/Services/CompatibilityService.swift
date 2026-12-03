import Fluent
import Foundation
import SQLKit

/// Régimes et allergènes déclarés dans le profil de santé (RG16, RG17), lus seulement avec un consentement actif
struct DietProfile: Sendable {
    let id: UUID
    let meatPreference: MeatPreference?
    let isVegetarian: Bool
    let isVegan: Bool
    let allergenIDs: Set<UUID>

    /// Halal, casher et sans porc excluent le porc (RG21)
    var excludesPork: Bool { meatPreference.map { [.halal, .kosher, .noPork].contains($0) } ?? false }
    /// Halal et casher : les autres viandes portent « certification non connue » (RG21)
    var needsCertification: Bool { meatPreference == .halal || meatPreference == .kosher }
}

/// Étiquettes d'un aliment utiles à la compatibilité
struct FoodLabels: Sendable {
    let containsMeat: Bool
    let containsPork: Bool
    let containsAnimalProduct: Bool
    let containsAlcohol: Bool
    let labelsVerified: Bool
    /// Allergènes de l'aliment : identifiant et code
    let allergens: [(id: UUID, code: String)]
}

/// Compatibilité d'un aliment avec le profil de santé (RG21). La même règle sert deux fois :
/// en Swift pour l'étiquette de chaque aliment, et en SQL pour exclure les incompatibles de la recherche.
/// Les deux sont écrites ici, côte à côte, pour qu'elles restent identiques.
enum CompatibilityService {
    /// Le poisson et les fruits de mer se lisent dans les allergènes (RG21) : ils contredisent le régime végétarien
    static let seafoodAllergenCodes = ["poisson", "crustaces", "mollusques"]

    /// Profil de régime de l'utilisateur, ou nil sans consentement actif ou sans profil.
    /// Sans profil, aucun conflit n'est possible : seul `unverified` peut s'appliquer (contrat).
    static func dietProfile(userID: UUID, on db: any Database) async throws -> DietProfile? {
        let sql = db as! any SQLDatabase
        guard let row = try await sql.raw("""
            SELECT hp.id_health_profile, hp.meat_preference, hp.is_vegetarian, hp.is_vegan
            FROM health_profile hp
            WHERE hp.id_user = \(bind: userID)
              AND EXISTS (SELECT 1 FROM health_consent c WHERE c.id_user = hp.id_user AND c.withdrawn_at IS NULL)
            """).first() else { return nil }
        let profileID = try row.decode(column: "id_health_profile", as: UUID.self)
        let allergens = try await sql.raw("""
            SELECT id_allergen FROM health_profile_allergen WHERE id_health_profile = \(bind: profileID)
            """).all().map { try $0.decode(column: "id_allergen", as: UUID.self) }
        return DietProfile(id: profileID,
                           meatPreference: try row.decode(column: "meat_preference", as: MeatPreference?.self),
                           isVegetarian: try row.decode(column: "is_vegetarian", as: Bool.self),
                           isVegan: try row.decode(column: "is_vegan", as: Bool.self),
                           allergenIDs: Set(allergens))
    }

    /// Étiquette d'un aliment : `incompatible` si une étiquette contredit un régime ou un allergène déclaré,
    /// sinon `unverified` si les étiquettes ne sont pas vérifiées (jamais compatible), sinon `compatible`
    static func compatibility(_ food: FoodLabels, profile: DietProfile?) -> CompatibilityDTO {
        var conflicts: [CompatibilityConflictDTO] = []
        var notices: [CompatibilityNotice] = []
        if let profile {
            for allergen in food.allergens.sorted(by: { $0.code < $1.code }) where profile.allergenIDs.contains(allergen.id) {
                conflicts.append(.init(kind: .allergen, code: allergen.code))
            }
            let hasSeafood = food.allergens.contains { seafoodAllergenCodes.contains($0.code) }
            if profile.isVegetarian && (food.containsMeat || hasSeafood) {
                conflicts.append(.init(kind: .vegetarian, code: "vegetarian"))
            }
            if profile.isVegan && food.containsAnimalProduct {
                conflicts.append(.init(kind: .vegan, code: "vegan"))
            }
            if profile.excludesPork && food.containsPork, let preference = profile.meatPreference {
                conflicts.append(.init(kind: .pork, code: preference.rawValue))
            }
            if profile.needsCertification && food.containsMeat && !food.containsPork {
                notices.append(.certificationUnknown)
            }
        }
        if !food.labelsVerified { notices.append(.labelsNotVerified) }
        if food.containsAlcohol { notices.append(.containsAlcohol) }

        let status: CompatibilityStatus = if !conflicts.isEmpty {
            .incompatible
        } else if !food.labelsVerified {
            .unverified
        } else {
            .compatible
        }
        return CompatibilityDTO(status: status, conflicts: conflicts, notices: notices)
    }

    /// Conditions SQL qui excluent les aliments incompatibles, sur l'alias `f` de la table `food`.
    /// Ce sont les conflits de `compatibility(_:profile:)`, écrits en SQL, avec des paramètres liés.
    static func compatibleOnly(_ profile: DietProfile) -> SQLQueryString {
        var clause: SQLQueryString = """
             AND NOT EXISTS (SELECT 1 FROM food_allergen fa
                JOIN health_profile_allergen hpa ON hpa.id_allergen = fa.id_allergen
                WHERE fa.id_food = f.id_food AND hpa.id_health_profile = \(bind: profile.id))
            """
        if profile.isVegetarian {
            clause += """
                 AND f.contains_meat = FALSE AND NOT EXISTS (SELECT 1 FROM food_allergen fs
                    JOIN allergen a ON a.id_allergen = fs.id_allergen
                    WHERE fs.id_food = f.id_food AND a.code IN (\(binds: seafoodAllergenCodes)))
                """
        }
        if profile.isVegan {
            clause += " AND f.contains_animal_product = FALSE"
        }
        if profile.excludesPork {
            clause += " AND f.contains_pork = FALSE"
        }
        return clause
    }
}
