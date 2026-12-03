import Foundation
import Vapor

/// Valeurs d'une ligne, ou somme de valeurs de lignes, à 2 décimales (RG26)
struct NutritionTotalsDTO: Content, Equatable {
    let kcal: Decimal
    let proteinG: Decimal
    let carbsG: Decimal
    let fatG: Decimal

    static let zero = NutritionTotalsDTO(kcal: 0, proteinG: 0, carbsG: 0, fatG: 0)

    static func + (a: Self, b: Self) -> Self {
        .init(kcal: a.kcal + b.kcal, proteinG: a.proteinG + b.proteinG, carbsG: a.carbsG + b.carbsG, fatG: a.fatG + b.fatG)
    }
}

extension Sequence where Element == NutritionTotalsDTO {
    /// Somme exacte : les valeurs sont déjà à 2 décimales, la somme aussi
    var total: NutritionTotalsDTO { reduce(.zero, +) }
}
