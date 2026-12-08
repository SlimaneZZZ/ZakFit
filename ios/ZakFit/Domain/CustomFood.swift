import Foundation

// Saisie d'un aliment personnalisé (UC13), envoyée par POST /appios/foods. Visible par son seul créateur (RG19).
struct CustomFoodDraft: Equatable, Sendable {
    var nameFr: String
    // Valeurs pour 100 g (RG18).
    var kcal: Decimal
    var protein: Decimal
    var carbs: Decimal
    var fat: Decimal
    var fiber: Decimal?
    var alcohol: Decimal?
    var foodGroupID: UUID?
    // Étiquettes (RG21) : porc ⇒ viande ⇒ produit animal, appliqué par le formulaire.
    var containsMeat = false
    var containsPork = false
    var containsAnimalProduct = false
    var containsAlcohol = false
    var allergenIDs: [UUID] = []
    // Une unité facultative (RG20) : libellé et poids en grammes.
    var portion: CustomFoodPortion?
}

struct CustomFoodPortion: Equatable, Sendable {
    var label: String
    var grams: Decimal
}

// Réponse de DELETE /appios/foods/{id} (RG22) : supprimé, ou archivé s'il sert déjà à un repas ou un favori.
enum FoodDeletionOutcome: String, Decodable, Sendable {
    case deleted
    case archived
}

// Contrôles d'un aliment personnalisé, avec les bornes exactes de l'API (FoodService.apply et checkedPortion).
enum CustomFoodRules {
    static let nameLength = 1...150
    static let kcalRange: ClosedRange<Decimal> = 0...900
    static let gramsRange: ClosedRange<Decimal> = 0...100
    static let maximumMacroSum: Decimal = 100
    static let portionLabelLength = 1...120
    static let maximumPortionGrams: Decimal = 2000
    // Alcool à partir duquel l'étiquette « alcool » est obligatoire.
    static let alcoholLabelThreshold = Decimal(string: "0.5")!

    // Comparé après l'arrondi à 4 décimales de l'API (FoodService.apply) : 0,49995 g compte pour 0,5 g.
    static func alcoholRequiresLabel(_ alcohol: Decimal) -> Bool {
        alcohol.rounded(scale: 4) >= alcoholLabelThreshold
    }

    // Le nom compte en points de code, comme MariaDB, après les espaces retirés.
    static func isValidName(_ text: String) -> Bool {
        nameLength.contains(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count)
    }

    // Énergie calculée (RG18, règlement UE 1169/2011), sur les valeurs arrondies comme l'API les enregistre.
    static func computedEnergy(protein: Decimal, carbs: Decimal, fat: Decimal, fiber: Decimal?, alcohol: Decimal?) -> Decimal {
        4 * protein.rounded(scale: 4) + 4 * carbs.rounded(scale: 4) + 9 * fat.rounded(scale: 4)
            + 2 * (fiber?.rounded(scale: 4) ?? 0) + 7 * (alcohol?.rounded(scale: 4) ?? 0)
    }

    // Écart toléré : 20 kcal ou 20 % de l'énergie déclarée, au plus favorable (NutritionRules.energyIsConsistent).
    static func tolerance(declared kcal: Decimal) -> Decimal {
        max(20, kcal.rounded(scale: 3) * Decimal(string: "0.2")!)
    }

    static func energyIsConsistent(declared kcal: Decimal, computed: Decimal) -> Bool {
        abs(kcal.rounded(scale: 3) - computed) <= tolerance(declared: kcal)
    }

    // Somme des macronutriments, arrondis à 4 décimales comme l'API.
    static func macroSum(protein: Decimal, carbs: Decimal, fat: Decimal) -> Decimal {
        protein.rounded(scale: 4) + carbs.rounded(scale: 4) + fat.rounded(scale: 4)
    }

    static func isValidPortionGrams(_ grams: Decimal) -> Bool {
        grams > 0 && grams.rounded(scale: 2) > 0 && grams <= maximumPortionGrams
    }
}
