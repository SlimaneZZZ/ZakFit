import Foundation
import Synchronization

#if DEBUG
// Faux dépôt des aliments : recherche sans casse ni accents, incompatibles masqués par défaut, pages comme l'API.
final class FakeFoodRepository: FoodRepository {
    private struct State {
        var foods: [FoodDetail]
        var allergens: [Allergen]
        var groups: [FoodGroup]
        var failure: AppError?
        var searchQueries: [FoodSearchQuery] = []
        var createdDrafts: [CustomFoodDraft] = []
        // Aliments déjà utilisés par un repas ou un favori : leur suppression les archive (RG22).
        var usedFoodIDs: Set<UUID> = []
        var deleteCallCount = 0
    }

    private let state: Mutex<State>

    init(
        foods: [FoodDetail] = FakeFoodCatalog.foods,
        allergens: [Allergen] = FakeFoodCatalog.allergens,
        groups: [FoodGroup] = FakeFoodCatalog.foodGroups,
        failure: AppError? = nil
    ) {
        self.state = Mutex(State(foods: foods, allergens: allergens, groups: groups, failure: failure))
    }

    // Aliments personnalisés reçus par createFood, dans l'ordre.
    var createdDrafts: [CustomFoodDraft] { state.withLock { $0.createdDrafts } }
    var deleteCallCount: Int { state.withLock { $0.deleteCallCount } }

    func markUsed(_ foodID: UUID) {
        state.withLock { _ = $0.usedFoodIDs.insert(foodID) }
    }

    // Recherches reçues, dans l'ordre : pour vérifier la pagination ou l'interrupteur des incompatibles.
    var searchQueries: [FoodSearchQuery] { state.withLock { $0.searchQueries } }

    func setFailure(_ failure: AppError?) {
        state.withLock { $0.failure = failure }
    }

    func searchFoods(_ query: FoodSearchQuery) async throws -> Page<FoodSummary> {
        let (foods, failure) = state.withLock { state in
            state.searchQueries.append(query)
            return (state.foods, state.failure)
        }
        if let failure { throw failure }

        let language = query.language?.rawValue ?? "fr"
        let text = query.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = foods.filter { food in
            guard !food.isArchived else { return false }
            if query.onlyCustom, !food.isCustom { return false }
            if !query.includeIncompatible, food.compatibility.status == .incompatible { return false }
            guard let text, !text.isEmpty else { return true }
            return Self.contains(food.name.fr, text) || food.name.en.map { Self.contains($0, text) } == true
        }
        let sorted = matches.sorted { lhs, rhs in
            let left = lhs.name.text(languageCode: language)
            let right = rhs.name.text(languageCode: language)
            if let text, !text.isEmpty {
                let leftFirst = Self.hasPrefix(left, text)
                let rightFirst = Self.hasPrefix(right, text)
                if leftFirst != rightFirst { return leftFirst }
            }
            return left.localizedStandardCompare(right) == .orderedAscending
        }
        let start = min((query.page - 1) * query.per, sorted.count)
        let end = min(start + query.per, sorted.count)
        return Page(items: sorted[start..<end].map(\.summary), page: query.page, per: query.per, total: sorted.count)
    }

    func food(id: UUID) async throws -> FoodDetail {
        let (food, failure) = state.withLock { state in
            (state.foods.first { $0.id == id }, state.failure)
        }
        if let failure { throw failure }
        guard let food else { throw AppError.notFound }
        return food
    }

    func allergens() async throws -> [Allergen] {
        let (allergens, failure) = state.withLock { ($0.allergens, $0.failure) }
        if let failure { throw failure }
        return allergens
    }

    func foodGroups() async throws -> [FoodGroup] {
        let (groups, failure) = state.withLock { ($0.groups, $0.failure) }
        if let failure { throw failure }
        return groups
    }

    // Contrôles de l'API (FoodService.apply) puis aliment personnalisé « non vérifié » (RG21).
    func createFood(_ draft: CustomFoodDraft) async throws -> FoodDetail {
        try state.withLock { state in
            state.createdDrafts.append(draft)
            if let failure = state.failure { throw failure }
            guard CustomFoodRules.isValidName(draft.nameFr) else {
                throw AppError.validation(reason: "Le nom français doit compter de 1 à 150 caractères.")
            }
            let computed = CustomFoodRules.computedEnergy(
                protein: draft.protein, carbs: draft.carbs, fat: draft.fat, fiber: draft.fiber, alcohol: draft.alcohol
            )
            guard CustomFoodRules.energyIsConsistent(declared: draft.kcal, computed: computed) else {
                throw AppError.validation(reason: "L'énergie déclarée est trop loin de celle calculée avec les macronutriments.")
            }
            let allergens = state.allergens.filter { draft.allergenIDs.contains($0.id) }
            guard allergens.count == draft.allergenIDs.count else { throw AppError.notFound }
            let food = FoodDetail(
                id: UUID(),
                ciqualCode: nil,
                name: LocalizedName(fr: draft.nameFr.trimmingCharacters(in: .whitespacesAndNewlines), en: nil),
                per100g: NutritionTotals(kcal: draft.kcal, proteinG: draft.protein, carbsG: draft.carbs, fatG: draft.fat),
                fiber100g: draft.fiber,
                alcohol100g: draft.alcohol,
                containsMeat: draft.containsMeat,
                containsPork: draft.containsPork,
                containsAnimalProduct: draft.containsAnimalProduct,
                containsAlcohol: draft.containsAlcohol,
                labelsVerified: false,
                isArchived: false,
                isCustom: true,
                foodGroup: state.groups.first { $0.id == draft.foodGroupID },
                allergens: allergens,
                portions: draft.portion.map {
                    [FoodPortion(id: UUID(), label: LocalizedName(fr: $0.label, en: $0.label), grams: $0.grams, provenance: nil)]
                } ?? [],
                compatibility: Compatibility(
                    status: .unverified,
                    conflicts: [],
                    notices: draft.containsAlcohol ? [.labelsNotVerified, .containsAlcohol] : [.labelsNotVerified]
                ),
                createdAt: Date()
            )
            state.foods.append(food)
            return food
        }
    }

    // Comme l'API : un aliment de base répond 403 métier ; un aliment utilisé est archivé, sinon supprimé.
    func deleteFood(id: UUID) async throws -> FoodDeletionOutcome {
        try state.withLock { state in
            state.deleteCallCount += 1
            if let failure = state.failure { throw failure }
            guard let index = state.foods.firstIndex(where: { $0.id == id }) else { throw AppError.notFound }
            guard state.foods[index].isCustom else { throw AppError.actionDenied }
            if state.usedFoodIDs.contains(id) {
                state.foods[index] = state.foods[index].archived
                return .archived
            }
            state.foods.remove(at: index)
            return .deleted
        }
    }

    private static func contains(_ name: String, _ text: String) -> Bool {
        name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func hasPrefix(_ name: String, _ text: String) -> Bool {
        name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
    }
}

extension FoodDetail {
    // Le même aliment, archivé (RG22).
    var archived: FoodDetail {
        FoodDetail(
            id: id, ciqualCode: ciqualCode, name: name, per100g: per100g, fiber100g: fiber100g, alcohol100g: alcohol100g,
            containsMeat: containsMeat, containsPork: containsPork, containsAnimalProduct: containsAnimalProduct,
            containsAlcohol: containsAlcohol, labelsVerified: labelsVerified, isArchived: true, isCustom: isCustom,
            foodGroup: foodGroup, allergens: allergens, portions: portions, compatibility: compatibility, createdAt: createdAt
        )
    }
}
#endif
