import Foundation

// Un résultat de la recherche d'aliments (UC12) : valeurs pour 100 g, sans unités ni allergènes.
struct FoodSummary: Equatable, Sendable, Identifiable {
    let id: UUID
    // Code CIQUAL d'un aliment de base, nil pour un aliment personnalisé : nom de l'illustration `ciqual-<code>`.
    let ciqualCode: String?
    let name: LocalizedName
    let per100g: NutritionTotals
    let foodGroupID: UUID?
    let isCustom: Bool
    let isArchived: Bool
    let compatibility: Compatibility
}

// Fiche d'un aliment (UC12, UC14) : étiquettes, allergènes, unités et compatibilité.
struct FoodDetail: Equatable, Sendable, Identifiable {
    let id: UUID
    let ciqualCode: String?
    let name: LocalizedName
    let per100g: NutritionTotals
    let fiber100g: Decimal?
    let alcohol100g: Decimal?
    let containsMeat: Bool
    let containsPork: Bool
    let containsAnimalProduct: Bool
    let containsAlcohol: Bool
    let labelsVerified: Bool
    let isArchived: Bool
    let isCustom: Bool
    let foodGroup: FoodGroup?
    let allergens: [Allergen]
    let portions: [FoodPortion]
    let compatibility: Compatibility
    let createdAt: Date
}

struct FoodGroup: Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let ciqualGroupCode: String
    let name: LocalizedName
}

// Un des 14 allergènes réglementaires (RG17). `code` est stable (`gluten`, `arachides`…) :
// l'app en tire ses libellés courts, plus lisibles que le nom réglementaire.
struct Allergen: Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let code: String
    let name: LocalizedName
}

// Unité d'un aliment (« 1 tranche », 32 g) : une quantité se saisit en grammes ou en unités (RG20).
struct FoodPortion: Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let label: LocalizedName
    let grams: Decimal
    let provenance: String?
}

// Langue de tri des résultats (`lang`) : les noms qui commencent par le texte d'abord, puis l'ordre alphabétique.
enum FoodSearchLanguage: String, Sendable {
    case fr
    case en
}

// Paramètres de GET /appios/foods. Le texte compte de 2 à 100 caractères, contrôlés par l'écran avant l'envoi.
struct FoodSearchQuery: Equatable, Sendable {
    var text: String?
    // false : les aliments incompatibles avec le profil sont masqués (RG21).
    var includeIncompatible = false
    // true : seulement les aliments personnalisés de l'utilisateur (« Mes aliments »).
    var onlyCustom = false
    var foodGroupID: UUID?
    var language: FoodSearchLanguage?
    var page = 1
    var per = 20
}
