import Foundation
import Vapor

/// Erreurs des aliments et de leurs unités (RG18 à RG22)
enum FoodsError: Error {
    case notFound
    case baseFoodReadOnly
    case archived
    case emptyUpdate
    case nullField(String)
    case invalidSearch
    case invalidNameFr
    case invalidNameEn
    case kcalOutOfRange
    case macroOutOfRange(String)
    case macroSumTooHigh
    case energyMismatch(declared: Decimal, computed: Decimal)
    case porkWithoutMeat
    case meatWithoutAnimalProduct
    case alcoholWithoutLabel
    case unknownFoodGroup
    case duplicateAllergen
    case tooManyAllergens
    case unknownAllergen
    case tooManyPortions
    case invalidPortionLabelFr
    case invalidPortionLabelEn
    case invalidPortionGrams
    case portionNotFound
    case portionInUse
    // Aliments de base (back-office)
    case baseNameEnRequired
    case baseFoodGroupRequired
    case baseMacroSumTooHigh
    case basePortionLabelEnRequired
    case invalidProvenance
}

extension FoodsError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .notFound, .unknownFoodGroup, .unknownAllergen, .portionNotFound: .notFound
        case .baseFoodReadOnly: .forbidden
        case .archived, .portionInUse: .conflict
        default: .badRequest
        }
    }

    var reason: String {
        switch self {
        case .notFound: "Aliment introuvable."
        case .baseFoodReadOnly: "Un aliment de base ne se modifie que dans le back-office."
        case .archived: "Cet aliment est archivé : il ne se modifie plus."
        case .emptyUpdate: "Aucun champ à modifier."
        case .nullField(let field): "Le champ \(field) ne peut pas être vide."
        case .invalidSearch: "La recherche doit compter de 2 à 100 caractères."
        case .invalidNameFr: "Le nom français doit compter de 1 à 150 caractères."
        case .invalidNameEn: "Le nom anglais compte 150 caractères au plus."
        case .kcalOutOfRange: "L'énergie doit être comprise entre 0 et 900 kcal pour 100 g."
        case .macroOutOfRange(let field): "Valeur hors bornes pour \(field) : de 0 à 100 g pour 100 g."
        case .macroSumTooHigh: "Protéines, glucides et lipides font au plus 100 g pour 100 g."
        case .energyMismatch(let declared, let computed):
            "L'énergie déclarée (\(declared) kcal) est trop loin de celle calculée avec les macronutriments "
                + "(\(computed) kcal) : l'écart toléré est de 20 kcal ou de 20 %."
        case .porkWithoutMeat: "Un aliment qui contient du porc contient de la viande."
        case .meatWithoutAnimalProduct: "Un aliment qui contient de la viande contient un produit animal."
        case .alcoholWithoutLabel: "Un aliment à 0,5 g d'alcool pour 100 g ou plus porte l'étiquette alcool."
        case .unknownFoodGroup: "Groupe d'aliments introuvable."
        case .duplicateAllergen: "Un allergène est présent deux fois dans la liste."
        case .tooManyAllergens: "La liste compte au plus 14 allergènes."
        case .unknownAllergen: "Allergène introuvable."
        case .tooManyPortions: "Un aliment se crée avec 10 unités au plus."
        case .invalidPortionLabelFr: "Le libellé français d'une unité doit compter de 1 à 120 caractères."
        case .invalidPortionLabelEn: "Le libellé anglais d'une unité compte 120 caractères au plus."
        case .invalidPortionGrams: "Le poids d'une unité doit être supérieur à 0 et d'au plus 2 000 g."
        case .portionNotFound: "Unité introuvable pour cet aliment."
        case .portionInUse: "Cette unité est utilisée par un repas ou un favori : elle ne peut pas être supprimée."
        case .baseNameEnRequired: "Le nom anglais d'un aliment de base est obligatoire (1 à 150 caractères)."
        case .baseFoodGroupRequired: "Le groupe d'un aliment de base est obligatoire."
        case .baseMacroSumTooHigh: "Protéines, glucides et lipides font au plus 100,5 g pour 100 g dans un aliment de base."
        case .basePortionLabelEnRequired: "Le libellé anglais d'une unité d'un aliment de base est obligatoire."
        case .invalidProvenance: "La provenance d'une unité compte 200 caractères au plus."
        }
    }
}
