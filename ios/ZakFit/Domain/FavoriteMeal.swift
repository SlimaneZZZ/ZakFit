import Foundation

// Une ligne de favori (RG27) : la saisie gardée (grammes ou unités) et ses valeurs recalculées avec les valeurs
// actuelles de l'aliment (`currentValues`, jamais stockées par l'API).
struct FavoriteMealLine: Equatable, Sendable, Identifiable {
    let id: UUID
    let foodID: UUID
    let ciqualCode: String?
    let foodName: LocalizedName
    // Aliment archivé depuis l'enregistrement du favori : il ne s'ajoute plus à un repas (RG22).
    let foodIsArchived: Bool
    // Toujours en grammes, même pour une ligne saisie en unités.
    let quantityG: Decimal
    let portion: MealLinePortion?
    let currentValues: NutritionTotals

    var quantity: LineQuantity {
        guard let portion else { return .grams(quantityG) }
        return .units(portionID: portion.id, count: portion.count)
    }
}

// Un repas favori (UC15, US14) : un nom unique pour l'utilisateur et des lignes. Partir d'un favori crée un nouveau
// repas, recalculé avec les valeurs actuelles (RG27).
struct FavoriteMeal: Equatable, Sendable, Identifiable {
    let id: UUID
    let name: String
    let createdAt: Date
    let lines: [FavoriteMealLine]
    // Somme des valeurs actuelles des lignes, calculée par l'API (lignes archivées comprises).
    let totals: NutritionTotals

    // Lignes qui passeront dans un repas : celles d'aliments archivés sont retirées (RG22).
    var usableLines: [FavoriteMealLine] { lines.filter { !$0.foodIsArchived } }

    var archivedLineCount: Int { lines.count - usableLines.count }

    // Total du repas qui sera créé : somme des lignes gardées, arrondie comme l'API (RG26).
    var usableTotals: NutritionTotals { usableLines.map(\.currentValues).total }
}

// Bornes du nom d'un favori, comme l'API (FavoriteMealService.checkedName) : 1 à 80 caractères, espaces retirés.
enum FavoriteMealName {
    static let maximumLength = 80

    static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MariaDB compte les points de code : la borne se compte de la même façon.
    static func isValid(_ text: String) -> Bool {
        (1...maximumLength).contains(trimmed(text).unicodeScalars.count)
    }
}
