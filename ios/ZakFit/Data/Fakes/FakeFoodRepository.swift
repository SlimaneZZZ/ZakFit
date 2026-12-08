import Foundation
import Synchronization

#if DEBUG
// Faux dépôt des aliments : recherche sans casse ni accents, incompatibles masqués par défaut, pages comme l'API.
final class FakeFoodRepository: FoodRepository {
    private struct State {
        var foods: [FoodDetail]
        var allergens: [Allergen]
        var failure: AppError?
        var searchQueries: [FoodSearchQuery] = []
    }

    private let state: Mutex<State>

    init(foods: [FoodDetail] = FakeFoodCatalog.foods, allergens: [Allergen] = FakeFoodCatalog.allergens, failure: AppError? = nil) {
        self.state = Mutex(State(foods: foods, allergens: allergens, failure: failure))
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

    private static func contains(_ name: String, _ text: String) -> Bool {
        name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func hasPrefix(_ name: String, _ text: String) -> Bool {
        name.range(of: text, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
    }
}
#endif
