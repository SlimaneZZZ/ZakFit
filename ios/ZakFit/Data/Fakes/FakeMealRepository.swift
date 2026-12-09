import Foundation
import Synchronization

#if DEBUG
// Faux dépôt des repas et du jour, en mémoire. Il applique les règles de l'API utiles aux écrans :
// jour futur refusé (RG23), 1 à 50 lignes et 1 à 5 000 g (RG24), aliment archivé refusé (RG22),
// valeurs calculées et figées (RG25), totaux sommés (RG26), `estimatedG` seulement pour une photo (RG28). Le même objet sert de MealRepository et de DayRepository,
// pour qu'un repas créé dans l'éditeur apparaisse dans la journée.
final class FakeMealRepository: MealRepository, DayRepository {
    private struct State {
        var meals: [Meal]
        var foods: [UUID: FoodDetail]
        var calorieTarget: DayCalorieTarget?
        var failure: AppError?
        var createCallCount = 0
        var updateCallCount = 0
        var deleteCallCount = 0
    }

    private let state: Mutex<State>
    private let clock: any Clock
    private let timeZone: TimeZone

    // Sans `meals`, la journée d'aujourd'hui compte 2 repas (petit-déjeuner et déjeuner) et la cible est de 2 440 kcal.
    init(
        clock: any Clock = SystemClock(),
        timeZone: TimeZone = TimeZone(identifier: "Europe/Paris")!,
        foods: [FoodDetail] = FakeFoodCatalog.foods,
        meals: [Meal]? = nil,
        failure: AppError? = nil
    ) {
        self.clock = clock
        self.timeZone = timeZone
        let today = LocalDate(clock.now(), in: timeZone)
        let catalog = Dictionary(uniqueKeysWithValues: foods.map { ($0.id, $0) })
        let target = FakeFoodCatalog.calorieTarget(today: today)
        let seeded = meals ?? Self.sampleDay(today: today, instant: clock.now(), foods: catalog)
        self.state = Mutex(State(meals: seeded, foods: catalog, calorieTarget: target, failure: failure))
    }

    var createCallCount: Int { state.withLock { $0.createCallCount } }
    var updateCallCount: Int { state.withLock { $0.updateCallCount } }
    var deleteCallCount: Int { state.withLock { $0.deleteCallCount } }

    func setFailure(_ failure: AppError?) {
        state.withLock { $0.failure = failure }
    }

    // nil : compte sans objectif calorique, le jour n'a pas de cible.
    func setCalorieTarget(_ target: DayCalorieTarget?) {
        state.withLock { $0.calorieTarget = target }
    }

    func meals(on day: LocalDate) async throws -> [Meal] {
        try state.withLock { state in
            if let failure = state.failure { throw failure }
            return Self.sorted(state.meals.filter { $0.eatenOn == day })
        }
    }

    func meal(id: UUID) async throws -> Meal {
        try state.withLock { state in
            if let failure = state.failure { throw failure }
            guard let meal = state.meals.first(where: { $0.id == id }) else { throw AppError.notFound }
            return meal
        }
    }

    func createMeal(_ draft: MealDraft, origin: MealOrigin) async throws -> Meal {
        let now = clock.now()
        let today = LocalDate(now, in: timeZone)
        return try state.withLock { state in
            state.createCallCount += 1
            if let failure = state.failure { throw failure }
            let lines = try Self.lines(for: draft, today: today, existing: [], foods: state.foods, origin: origin)
            let meal = Meal(
                id: UUID(),
                mealType: draft.mealType,
                eatenOn: draft.eatenOn,
                origin: origin,
                lines: lines,
                totals: lines.map(\.values).total,
                createdAt: now,
                updatedAt: now
            )
            state.meals.append(meal)
            return meal
        }
    }

    func updateMeal(id: UUID, with draft: MealDraft) async throws -> Meal {
        let now = clock.now()
        let today = LocalDate(now, in: timeZone)
        return try state.withLock { state in
            state.updateCallCount += 1
            if let failure = state.failure { throw failure }
            guard let index = state.meals.firstIndex(where: { $0.id == id }) else { throw AppError.notFound }
            let current = state.meals[index]
            let lines = try Self.lines(for: draft, today: today, existing: current.lines, foods: state.foods)
            let meal = Meal(
                id: id,
                mealType: draft.mealType,
                eatenOn: draft.eatenOn,
                origin: current.origin,
                lines: lines,
                totals: lines.map(\.values).total,
                createdAt: current.createdAt,
                updatedAt: now
            )
            state.meals[index] = meal
            return meal
        }
    }

    func deleteMeal(id: UUID) async throws {
        try state.withLock { state in
            state.deleteCallCount += 1
            if let failure = state.failure { throw failure }
            guard let index = state.meals.firstIndex(where: { $0.id == id }) else { throw AppError.notFound }
            state.meals.remove(at: index)
        }
    }

    func day(_ date: LocalDate) async throws -> MealDay {
        let today = LocalDate(clock.now(), in: timeZone)
        return try state.withLock { state in
            if let failure = state.failure { throw failure }
            // Comme HistoryController : un jour futur répond 400.
            guard date <= today else { throw AppError.validation(reason: "Le jour demandé ne peut pas être dans le futur.") }
            let meals = Self.sorted(state.meals.filter { $0.eatenOn == date })
            return MealDay(date: date, meals: meals, consumed: meals.map(\.totals).total, calorieTarget: state.calorieTarget)
        }
    }

    // Par type dans l'ordre de la journée, puis par création, comme MealService.list.
    private static func sorted(_ meals: [Meal]) -> [Meal] {
        let rank = Dictionary(uniqueKeysWithValues: MealType.allCases.enumerated().map { ($1, $0) })
        return meals.sorted { lhs, rhs in
            if lhs.mealType != rhs.mealType { return rank[lhs.mealType]! < rank[rhs.mealType]! }
            return lhs.createdAt < rhs.createdAt
        }
    }

    // Lignes d'un repas comme MealService : une ligne gardée à la même saisie garde ses valeurs (RG25).
    // `origin` n'est donné qu'à la création : `estimatedG` y est refusé hors photo, et borné à 0…5 000 g (RG28).
    // En modification, comme l'API, une ligne ajoutée n'a pas d'estimation et une ligne gardée garde la sienne.
    private static func lines(
        for draft: MealDraft,
        today: LocalDate,
        existing: [MealLine],
        foods: [UUID: FoodDetail],
        origin: MealOrigin? = nil
    ) throws -> [MealLine] {
        guard draft.eatenOn <= today else {
            throw AppError.validation(reason: "Le jour d'un repas ne peut pas être dans le futur.")
        }
        guard (1...50).contains(draft.lines.count) else {
            throw AppError.validation(reason: "Un repas compte de 1 à 50 lignes.")
        }
        if let origin {
            for estimate in draft.lines.compactMap(\.estimatedG) {
                guard origin == .photo else {
                    throw AppError.validation(reason: "Les grammes estimés (estimatedG) ne s'envoient que pour un repas issu d'une photo.")
                }
                guard estimate >= 0, estimate <= 5000 else {
                    throw AppError.validation(reason: "Les grammes estimés doivent être compris entre 0 et 5 000 g.")
                }
            }
        }
        let ids = draft.lines.compactMap(\.id)
        guard Set(ids).count == ids.count else {
            throw AppError.validation(reason: "Une ligne est présente deux fois dans la liste.")
        }
        let lines = try draft.lines.map { input in
            if let id = input.id {
                guard let kept = existing.first(where: { $0.id == id }) else { throw AppError.notFound }
                guard kept.foodID == input.foodID else {
                    throw AppError.validation(reason: "Une ligne existante ne change pas d'aliment.")
                }
                if kept.quantity == input.quantity { return kept }
                // Ligne modifiée : recalculée même si l'aliment a été archivé depuis.
                guard let food = foods[input.foodID] else { throw AppError.notFound }
                return try line(id: id, food: food, quantity: input.quantity, estimatedG: kept.estimatedG)
            }
            guard let food = foods[input.foodID] else { throw AppError.notFound }
            guard !food.isArchived else { throw AppError.conflict(reason: .archivedFood) }
            let estimate = origin == nil ? nil : input.estimatedG?.rounded(scale: 2)
            return try line(id: UUID(), food: food, quantity: input.quantity, estimatedG: estimate)
        }
        return lines.sorted { $0.foodName.fr.localizedStandardCompare($1.foodName.fr) == .orderedAscending }
    }

    private static func line(id: UUID, food: FoodDetail, quantity: LineQuantity, estimatedG: Decimal? = nil) throws -> MealLine {
        let grams: Decimal
        var portion: MealLinePortion?
        switch quantity {
        case .grams(let value):
            // Comme l'API (NutritionLines.quantity) : bornes sur la valeur reçue, puis grammes arrondis à 2 décimales.
            guard value >= 1, value <= 5000 else {
                throw AppError.validation(reason: "La quantité d'une ligne doit être comprise entre 1 et 5 000 g.")
            }
            grams = value.rounded(scale: 2)
        case .units(let portionID, let count):
            guard let unit = food.portions.first(where: { $0.id == portionID }) else { throw AppError.notFound }
            guard count > 0, count <= Decimal(string: "9999.99")! else {
                throw AppError.validation(reason: "Le nombre d'unités d'une ligne doit être supérieur à 0 et d'au plus 9 999,99.")
            }
            grams = unit.grams * count
            portion = MealLinePortion(id: unit.id, label: unit.label, count: count)
        }
        guard grams >= 1, grams <= 5000 else {
            throw AppError.validation(reason: "La quantité d'une ligne doit être comprise entre 1 et 5 000 g.")
        }
        return MealLine(
            id: id,
            foodID: food.id,
            ciqualCode: food.ciqualCode,
            foodName: food.name,
            foodIsArchived: food.isArchived,
            quantityG: grams,
            portion: portion,
            values: food.per100g.line(grams: grams),
            estimatedG: estimatedG
        )
    }

    // Petit-déjeuner (flocons d'avoine, banane, lait) et déjeuner (poulet, riz, huile d'olive), saisis aujourd'hui.
    private static func sampleDay(today: LocalDate, instant: Date, foods: [UUID: FoodDetail]) -> [Meal] {
        func meal(_ type: MealType, _ entries: [(FoodDetail, LineQuantity)], minutesAgo: Double) -> Meal? {
            let lines = entries.compactMap { food, quantity in
                foods[food.id].flatMap { try? line(id: UUID(), food: $0, quantity: quantity) }
            }
            guard !lines.isEmpty else { return nil }
            let createdAt = instant.addingTimeInterval(-minutesAgo * 60)
            return Meal(
                id: UUID(),
                mealType: type,
                eatenOn: today,
                origin: .manual,
                lines: lines.sorted { $0.foodName.fr.localizedStandardCompare($1.foodName.fr) == .orderedAscending },
                totals: lines.map(\.values).total,
                createdAt: createdAt,
                updatedAt: createdAt
            )
        }
        let banana = FakeFoodCatalog.banana
        let oil = FakeFoodCatalog.oliveOil
        let chicken = FakeFoodCatalog.chickenBreast
        return [
            meal(.breakfast, [
                (FakeFoodCatalog.oatFlakes, .grams(60)),
                (banana, .units(portionID: banana.portions[0].id, count: 1)),
                (FakeFoodCatalog.semiSkimmedMilk, .grams(200)),
            ], minutesAgo: 240),
            meal(.lunch, [
                (chicken, .units(portionID: chicken.portions[0].id, count: 1)),
                (FakeFoodCatalog.cookedWhiteRice, .grams(150)),
                (oil, .units(portionID: oil.portions[0].id, count: 1)),
            ], minutesAgo: 30),
        ].compactMap { $0 }
    }
}
#endif
