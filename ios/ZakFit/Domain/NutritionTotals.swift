import Foundation

// Énergie et macronutriments : valeurs pour 100 g d'un aliment, d'une ligne, d'un repas ou d'un jour.
struct NutritionTotals: Equatable, Hashable, Sendable {
    let kcal: Decimal
    let proteinG: Decimal
    let carbsG: Decimal
    let fatG: Decimal

    static let zero = NutritionTotals(kcal: 0, proteinG: 0, carbsG: 0, fatG: 0)

    static func + (lhs: NutritionTotals, rhs: NutritionTotals) -> NutritionTotals {
        NutritionTotals(
            kcal: lhs.kcal + rhs.kcal,
            proteinG: lhs.proteinG + rhs.proteinG,
            carbsG: lhs.carbsG + rhs.carbsG,
            fatG: lhs.fatG + rhs.fatG
        )
    }

    // Valeurs d'une ligne à partir des valeurs pour 100 g, comme l'API (RG24, NutritionRules.lineValues) :
    // valeur × grammes / 100, arrondie à 2 décimales. Sert aux totaux provisoires avant l'envoi.
    func line(grams: Decimal) -> NutritionTotals {
        func value(_ per100g: Decimal) -> Decimal { (per100g * grams / 100).rounded(scale: 2) }
        return NutritionTotals(kcal: value(kcal), proteinG: value(proteinG), carbsG: value(carbsG), fatG: value(fatG))
    }
}

extension Sequence where Element == NutritionTotals {
    // Somme des lignes ou des repas (RG26).
    var total: NutritionTotals { reduce(.zero, +) }
}

extension Decimal {
    // Arrondi au plus proche, la moitié en s'éloignant de zéro (.plain), comme l'API.
    func rounded(scale: Int) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }
}
