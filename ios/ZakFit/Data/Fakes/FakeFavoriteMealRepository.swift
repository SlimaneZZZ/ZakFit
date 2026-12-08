import Foundation
import Synchronization

#if DEBUG
// Faux dépôt des favoris, en mémoire. Il applique les règles de l'API utiles aux écrans : nom de 1 à 80 caractères,
// unique sans casse ni accents (409), aliment archivé refusé (409), lignes recalculées aux valeurs actuelles (RG27).
final class FakeFavoriteMealRepository: FavoriteMealRepository {
    private struct Stored {
        let id: UUID
        var name: String
        let createdAt: Date
        var lines: [(id: UUID, input: MealLineInput)]
    }

    private struct State {
        var favorites: [Stored]
        var foods: [UUID: FoodDetail]
        var failure: AppError?
        var createCallCount = 0
        var renameCallCount = 0
        var deleteCallCount = 0
        var createdLines: [[MealLineInput]] = []
    }

    private let state: Mutex<State>

    // Sans `favorites`, deux favoris proches de ceux de Zak : « Petit-déj avoine » et « Bowl poulet riz ».
    init(foods: [FoodDetail] = FakeFoodCatalog.foods, favorites: [(name: String, lines: [MealLineInput])]? = nil, failure: AppError? = nil) {
        let catalog = Dictionary(uniqueKeysWithValues: foods.map { ($0.id, $0) })
        let seeded = (favorites ?? Self.sample).enumerated().map { index, favorite in
            Stored(
                id: UUID(),
                name: favorite.name,
                createdAt: Date(timeIntervalSince1970: 1_796_000_000 + Double(index)),
                lines: favorite.lines.map { (UUID(), $0) }
            )
        }
        state = Mutex(State(favorites: seeded, foods: catalog, failure: failure))
    }

    var createCallCount: Int { state.withLock { $0.createCallCount } }
    var renameCallCount: Int { state.withLock { $0.renameCallCount } }
    var deleteCallCount: Int { state.withLock { $0.deleteCallCount } }
    // Lignes reçues par chaque POST, dans l'ordre.
    var createdLines: [[MealLineInput]] { state.withLock { $0.createdLines } }

    func setFailure(_ failure: AppError?) {
        state.withLock { $0.failure = failure }
    }

    // Archive un aliment après coup : la ligne du favori le signale (`foodIsArchived`).
    func archive(foodID: UUID) {
        state.withLock { state in
            state.foods[foodID] = state.foods[foodID]?.archived
        }
    }

    func favorites() async throws -> [FavoriteMeal] {
        try state.withLock { state in
            if let failure = state.failure { throw failure }
            return try state.favorites
                .map { try Self.favorite($0, foods: state.foods) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    func favorite(id: UUID) async throws -> FavoriteMeal {
        try state.withLock { state in
            if let failure = state.failure { throw failure }
            guard let stored = state.favorites.first(where: { $0.id == id }) else { throw AppError.notFound }
            return try Self.favorite(stored, foods: state.foods)
        }
    }

    func createFavorite(name: String, lines: [MealLineInput]) async throws -> FavoriteMeal {
        try state.withLock { state in
            state.createCallCount += 1
            state.createdLines.append(lines)
            if let failure = state.failure { throw failure }
            let name = try Self.checkedName(name, among: state.favorites, except: nil)
            guard (1...50).contains(lines.count) else {
                throw AppError.validation(reason: "Un favori compte de 1 à 50 lignes.")
            }
            for line in lines {
                guard let food = state.foods[line.foodID] else { throw AppError.notFound }
                // L'API répond 409 avec le texte de LinesError.archivedFood, que l'app lit (APIClient.conflictReason).
                guard !food.isArchived else { throw AppError.conflict(reason: .favoriteArchivedFood) }
            }
            let stored = Stored(id: UUID(), name: name, createdAt: Date(), lines: lines.map { (UUID(), $0) })
            state.favorites.append(stored)
            return try Self.favorite(stored, foods: state.foods)
        }
    }

    func renameFavorite(id: UUID, to name: String) async throws -> FavoriteMeal {
        try state.withLock { state in
            state.renameCallCount += 1
            if let failure = state.failure { throw failure }
            guard let index = state.favorites.firstIndex(where: { $0.id == id }) else { throw AppError.notFound }
            state.favorites[index].name = try Self.checkedName(name, among: state.favorites, except: id)
            return try Self.favorite(state.favorites[index], foods: state.foods)
        }
    }

    func deleteFavorite(id: UUID) async throws {
        try state.withLock { state in
            state.deleteCallCount += 1
            if let failure = state.failure { throw failure }
            guard let index = state.favorites.firstIndex(where: { $0.id == id }) else { throw AppError.notFound }
            state.favorites.remove(at: index)
        }
    }

    private static func checkedName(_ raw: String, among favorites: [Stored], except id: UUID?) throws -> String {
        let name = FavoriteMealName.trimmed(raw)
        guard FavoriteMealName.isValid(name) else {
            throw AppError.validation(reason: "Le nom d'un favori doit compter de 1 à 80 caractères.")
        }
        let taken = favorites.contains { favorite in
            favorite.id != id && favorite.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        if taken { throw AppError.conflict(reason: .favoriteNameTaken) }
        return name
    }

    // Lignes aux valeurs actuelles des aliments, triées par nom comme l'API.
    private static func favorite(_ stored: Stored, foods: [UUID: FoodDetail]) throws -> FavoriteMeal {
        let lines = try stored.lines.map { id, input -> FavoriteMealLine in
            guard let food = foods[input.foodID] else { throw AppError.notFound }
            let grams: Decimal
            var portion: MealLinePortion?
            switch input.quantity {
            case .grams(let value):
                grams = value.rounded(scale: 2)
            case .units(let portionID, let count):
                guard let unit = food.portions.first(where: { $0.id == portionID }) else { throw AppError.notFound }
                grams = unit.grams * count
                portion = MealLinePortion(id: unit.id, label: unit.label, count: count)
            }
            return FavoriteMealLine(
                id: id,
                foodID: food.id,
                ciqualCode: food.ciqualCode,
                foodName: food.name,
                foodIsArchived: food.isArchived,
                quantityG: grams,
                portion: portion,
                currentValues: food.per100g.line(grams: grams)
            )
        }
        .sorted { $0.foodName.fr.localizedStandardCompare($1.foodName.fr) == .orderedAscending }
        return FavoriteMeal(id: stored.id, name: stored.name, createdAt: stored.createdAt, lines: lines, totals: lines.map(\.currentValues).total)
    }

    private static var sample: [(name: String, lines: [MealLineInput])] {
        let banana = FakeFoodCatalog.banana
        let chicken = FakeFoodCatalog.chickenBreast
        let oil = FakeFoodCatalog.oliveOil
        return [
            ("Petit-déj avoine", [
                MealLineInput(foodID: FakeFoodCatalog.oatFlakes.id, quantity: .grams(50)),
                MealLineInput(foodID: FakeFoodCatalog.semiSkimmedMilk.id, quantity: .grams(200)),
                MealLineInput(foodID: banana.id, quantity: .units(portionID: banana.portions[0].id, count: 1)),
            ]),
            ("Bowl poulet riz", [
                MealLineInput(foodID: chicken.id, quantity: .units(portionID: chicken.portions[0].id, count: 1)),
                MealLineInput(foodID: FakeFoodCatalog.cookedWhiteRice.id, quantity: .grams(150)),
                MealLineInput(foodID: oil.id, quantity: .units(portionID: oil.portions[0].id, count: 1)),
            ]),
        ]
    }
}
#endif
