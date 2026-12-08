import Foundation
@testable import ZakFit

// Aliments et repas construits pour les tests du lot 3 (pages, aliment archivé, valeurs figées).
enum FoodTestData {
    // Égalité de valeur de deux Decimal. Sur le simulateur, `==` a répondu faux pour 99 + 70 face à 169
    // (représentations différentes de la même valeur) : la différence nulle ne dépend pas de la représentation.
    static func same(_ lhs: Decimal, _ rhs: Decimal) -> Bool {
        (lhs - rhs).isZero
    }

    // Copie d'un aliment du catalogue avec un autre id, un autre nom et, au besoin, archivé ou avec d'autres unités.
    static func copy(
        _ food: FoodDetail, id: UUID = UUID(), name: String? = nil, archived: Bool? = nil, portions: [FoodPortion]? = nil
    ) -> FoodDetail {
        FoodDetail(
            id: id,
            ciqualCode: food.ciqualCode,
            name: name.map { LocalizedName(fr: $0, en: nil) } ?? food.name,
            per100g: food.per100g,
            fiber100g: food.fiber100g,
            alcohol100g: food.alcohol100g,
            containsMeat: food.containsMeat,
            containsPork: food.containsPork,
            containsAnimalProduct: food.containsAnimalProduct,
            containsAlcohol: food.containsAlcohol,
            labelsVerified: food.labelsVerified,
            isArchived: archived ?? food.isArchived,
            isCustom: food.isCustom,
            foodGroup: food.foodGroup,
            allergens: food.allergens,
            portions: portions ?? food.portions,
            compatibility: food.compatibility,
            createdAt: food.createdAt
        )
    }

    // « Pain 1 » … « Pain n » : de quoi remplir plusieurs pages.
    static func breads(count: Int) -> [FoodDetail] {
        (1...count).map { copy(FakeFoodCatalog.cookedWhiteRice, name: "Pain \($0)") }
    }

    // Ligne enregistrée avec des valeurs figées choisies (qui peuvent différer du calcul du jour, RG25).
    static func savedLine(_ food: FoodDetail, quantity: LineQuantity, values: NutritionTotals? = nil) -> MealLine {
        let grams: Decimal
        var portion: MealLinePortion?
        switch quantity {
        case .grams(let value):
            grams = value
        case .units(let portionID, let count):
            let unit = food.portions.first { $0.id == portionID }!
            grams = unit.grams * count
            portion = MealLinePortion(id: unit.id, label: unit.label, count: count)
        }
        return MealLine(
            id: UUID(),
            foodID: food.id,
            ciqualCode: food.ciqualCode,
            foodName: food.name,
            foodIsArchived: food.isArchived,
            quantityG: grams,
            portion: portion,
            values: values ?? food.per100g.line(grams: grams),
            estimatedG: nil
        )
    }

    static func meal(_ type: MealType, on day: LocalDate, lines: [MealLine], at instant: Date) -> Meal {
        Meal(
            id: UUID(),
            mealType: type,
            eatenOn: day,
            origin: .manual,
            lines: lines,
            totals: lines.map(\.values).total,
            createdAt: instant,
            updatedAt: instant
        )
    }
}
