import Foundation

// Type de repas (RG23), dans l'ordre de la journée : c'est l'ordre d'affichage.
enum MealType: String, Codable, Sendable, CaseIterable, Identifiable {
    case breakfast
    case lunch
    case dinner
    case snack

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .breakfast:
            LocalizedStringResource("Petit-déjeuner", comment: "Type de repas.")
        case .lunch:
            LocalizedStringResource("Déjeuner", comment: "Type de repas.")
        case .dinner:
            LocalizedStringResource("Dîner", comment: "Type de repas.")
        case .snack:
            LocalizedStringResource("Collation", comment: "Type de repas.")
        }
    }
}

// Origine d'un repas (RG28). Elle ne change plus après la création.
enum MealOrigin: String, Codable, Sendable {
    case manual
    case favorite
    case photo
}

// Quantité d'une ligne : des grammes, ou un nombre d'unités d'un aliment (RG20). L'API enregistre des grammes.
enum LineQuantity: Equatable, Hashable, Sendable {
    case grams(Decimal)
    case units(portionID: UUID, count: Decimal)
}

// Une ligne de repas, valeurs figées par l'API à l'enregistrement (RG25), triées par nom d'aliment.
struct MealLine: Equatable, Sendable, Identifiable {
    let id: UUID
    let foodID: UUID
    let ciqualCode: String?
    let foodName: LocalizedName
    let foodIsArchived: Bool
    // Toujours en grammes, même pour une ligne saisie en unités.
    let quantityG: Decimal
    let portion: MealLinePortion?
    let values: NutritionTotals
    // Grammes estimés par l'analyse d'une photo (RG28), sinon nil.
    let estimatedG: Decimal?

    var quantity: LineQuantity {
        guard let portion else { return .grams(quantityG) }
        return .units(portionID: portion.id, count: portion.count)
    }

    // La même saisie, avec l'id : renvoyée telle quelle dans un PUT, la ligne garde ses valeurs (RG25).
    var input: MealLineInput {
        MealLineInput(id: id, foodID: foodID, quantity: quantity)
    }
}

// Unité choisie pour une ligne, gardée pour l'affichage (« 2 tranches · 64 g »).
struct MealLinePortion: Equatable, Sendable {
    let id: UUID
    let label: LocalizedName
    let count: Decimal
}

struct Meal: Equatable, Sendable, Identifiable {
    let id: UUID
    let mealType: MealType
    let eatenOn: LocalDate
    let origin: MealOrigin
    let lines: [MealLine]
    // Somme des lignes, calculée par l'API (RG26).
    let totals: NutritionTotals
    let createdAt: Date
    let updatedAt: Date

    var draft: MealDraft {
        MealDraft(mealType: mealType, eatenOn: eatenOn, lines: lines.map(\.input))
    }
}

// Ligne envoyée à l'API. `id` vide : ligne ajoutée. Avec `id` : ligne gardée, recalculée seulement si la quantité change.
struct MealLineInput: Equatable, Hashable, Sendable {
    var id: UUID?
    var foodID: UUID
    var quantity: LineQuantity
    // Grammes estimés par l'analyse d'une photo (RG28) : envoyés seulement à la création d'un repas d'origine photo.
    var estimatedG: Decimal?
}

// Saisie d'un repas, pour la création (POST) et la modification (PUT, liste complète des lignes).
// Aucune valeur nutritionnelle : l'API les calcule (RG24).
struct MealDraft: Equatable, Sendable {
    var mealType: MealType
    var eatenOn: LocalDate
    var lines: [MealLineInput]
}

// Le jour affiché par l'écran Repas : ses repas, le total consommé et la cible de ce jour-là (RG52).
struct MealDay: Equatable, Sendable {
    let date: LocalDate
    let meals: [Meal]
    let consumed: NutritionTotals
    // nil sans objectif calorique (nouveau compte) : le bandeau montre alors « X kcal ».
    let calorieTarget: DayCalorieTarget?
}

enum CalorieGoalMode: String, Codable, Sendable {
    case computed
    case manual
}

struct DayCalorieTarget: Equatable, Sendable {
    let kcal: Int
    let proteinG: Int
    let carbsG: Int
    let fatG: Int
    let mode: CalorieGoalMode
    let effectiveFrom: LocalDate
}
