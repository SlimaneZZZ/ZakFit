import Foundation

/// Valeurs pour 100 g d'un aliment, lues en base
struct FoodValues100g: Sendable {
    let kcal: Decimal
    let protein: Decimal
    let carbs: Decimal
    let fat: Decimal
}

/// Calculs et contrôles nutritionnels (02-formules.md §5). Tout se calcule en Decimal, sans arrondi intermédiaire.
enum NutritionRules {
    /// Bornes d'une ligne de repas ou de favori, en grammes (RG24)
    static let lineGrams: ClosedRange<Decimal> = 1...5000

    /// RG24 : valeur d'une ligne = valeur pour 100 g × grammes / 100, arrondie à 2 décimales au moment de stocker
    static func lineValues(_ food: FoodValues100g, grams: Decimal) -> NutritionTotalsDTO {
        func value(_ per100g: Decimal) -> Decimal { (per100g * grams / 100).rounded(scale: 2) }
        return NutritionTotalsDTO(kcal: value(food.kcal), proteinG: value(food.protein),
                                  carbsG: value(food.carbs), fatG: value(food.fat))
    }

    /// RG18, coefficients du règlement UE 1169/2011 : fibres et alcool inconnus comptent pour 0 ici seulement
    static func computedEnergy(protein: Decimal, carbs: Decimal, fat: Decimal,
                               fiber: Decimal?, alcohol: Decimal?) -> Decimal {
        4 * protein + 4 * carbs + 9 * fat + 2 * (fiber ?? 0) + 7 * (alcohol ?? 0)
    }

    /// RG18 : écart toléré d'au plus 20 kcal ou 20 % de l'énergie déclarée, au plus favorable
    static func energyIsConsistent(declared: Decimal, computed: Decimal) -> Bool {
        let gap = abs(declared - computed)
        return gap <= max(20, declared * Decimal(string: "0.2")!)
    }
}
