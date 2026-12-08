import Foundation
import Testing
@testable import ZakFit

struct FakeMealRepositoryTests {
    // 10 h UTC le 7 décembre : 11 h à Paris.
    private let clock = FixedClock(instant: try! Date("2026-12-07T10:00:00Z", strategy: .iso8601))
    private let today = LocalDate("2026-12-07")!

    @Test func lineValuesAreRoundedLikeTheAPI() {
        let egg = FakeFoodCatalog.rawEgg.per100g
        #expect(egg.line(grams: 100) == NutritionTotals(kcal: 140, proteinG: Decimal(string: "12.8")!, carbsG: Decimal(string: "0.06")!, fatG: Decimal(string: "9.83")!))
        // 9,83 × 15 / 100 = 1,4745 → 1,47 ; 0,06 × 25 / 100 = 0,015 → 0,02 (moitié vers le haut).
        #expect(egg.line(grams: 15).fatG == Decimal(string: "1.47"))
        #expect(egg.line(grams: 25).carbsG == Decimal(string: "0.02"))
    }

    @Test func sampleDayHasTwoMealsAndTarget() async throws {
        let repository = FakeMealRepository(clock: clock)
        let day = try await repository.day(today)

        #expect(day.meals.map(\.mealType) == [.breakfast, .lunch])
        #expect(day.calorieTarget?.kcal == 2440)
        #expect(day.consumed == day.meals.map(\.totals).total)
        #expect(day.consumed.kcal > 0)
        #expect(try await repository.day(today.adding(days: -1)).meals.isEmpty)
    }

    @Test func futureDayIsRefused() async throws {
        let repository = FakeMealRepository(clock: clock)
        await #expect(throws: AppError.self) {
            _ = try await repository.day(today.adding(days: 1))
        }
        let draft = MealDraft(mealType: .snack, eatenOn: today.adding(days: 1), lines: [
            MealLineInput(foodID: FakeFoodCatalog.banana.id, quantity: .grams(120)),
        ])
        await #expect(throws: AppError.self) {
            _ = try await repository.createMeal(draft, origin: .manual)
        }
    }

    // Œuf, 2 unités de 50 g → ligne de 100 g et 140 kcal ; le repas apparaît dans la journée.
    @Test func createdMealAppearsInTheDay() async throws {
        let repository = FakeMealRepository(clock: clock)
        let before = try await repository.day(today)
        let egg = FakeFoodCatalog.rawEgg
        let draft = MealDraft(mealType: .snack, eatenOn: today, lines: [
            MealLineInput(foodID: egg.id, quantity: .units(portionID: egg.portions[0].id, count: 2)),
        ])
        let meal = try await repository.createMeal(draft, origin: .manual)

        #expect(meal.lines[0].quantityG == 100)
        #expect(meal.lines[0].values.kcal == 140)
        let after = try await repository.day(today)
        #expect(after.meals.map(\.mealType) == [.breakfast, .lunch, .snack])
        #expect(after.consumed.kcal == before.consumed.kcal + 140)
        #expect(repository.createCallCount == 1)
    }

    // RG25 : une ligne gardée à la même saisie garde ses valeurs, une ligne modifiée est recalculée.
    @Test func updateRecalculatesOnlyChangedLines() async throws {
        let repository = FakeMealRepository(clock: clock)
        let breakfast = try #require(try await repository.meals(on: today).first)
        var draft = breakfast.draft
        let changedIndex = try #require(draft.lines.firstIndex { $0.foodID == FakeFoodCatalog.oatFlakes.id })
        draft.lines[changedIndex].quantity = .grams(80)
        let updated = try await repository.updateMeal(id: breakfast.id, with: draft)

        for line in updated.lines where line.foodID != FakeFoodCatalog.oatFlakes.id {
            #expect(breakfast.lines.contains(line))
        }
        let oats = try #require(updated.lines.first { $0.foodID == FakeFoodCatalog.oatFlakes.id })
        #expect(oats.values.kcal == Decimal(string: "295.2"))
        #expect(updated.totals == updated.lines.map(\.values).total)
    }

    @Test func archivedFoodIsRefusedWithConflict() async throws {
        let archived = FakeFoodCatalog.banana
        let food = FoodDetail(
            id: archived.id, ciqualCode: archived.ciqualCode, name: archived.name, per100g: archived.per100g,
            fiber100g: nil, alcohol100g: nil, containsMeat: false, containsPork: false, containsAnimalProduct: false,
            containsAlcohol: false, labelsVerified: true, isArchived: true, isCustom: false, foodGroup: nil,
            allergens: [], portions: [], compatibility: archived.compatibility, createdAt: archived.createdAt
        )
        let repository = FakeMealRepository(clock: clock, foods: [food], meals: [])
        let draft = MealDraft(mealType: .snack, eatenOn: today, lines: [MealLineInput(foodID: food.id, quantity: .grams(120))])
        await #expect(throws: AppError.conflict(reason: .archivedFood)) {
            _ = try await repository.createMeal(draft, origin: .manual)
        }
    }

    @Test func deleteRemovesTheMeal() async throws {
        let repository = FakeMealRepository(clock: clock)
        let lunch = try #require(try await repository.meals(on: today).last)
        try await repository.deleteMeal(id: lunch.id)
        #expect(try await repository.meals(on: today).map(\.mealType) == [.breakfast])
        await #expect(throws: AppError.notFound) {
            try await repository.deleteMeal(id: lunch.id)
        }
    }

    // Profil de Zak : le beurre de cacahuète n'apparaît qu'avec l'interrupteur des incompatibles.
    @Test func fakeSearchHidesIncompatibleFoodsByDefault() async throws {
        let repository = FakeFoodRepository()
        let hidden = try await repository.searchFoods(FoodSearchQuery(text: "arachide"))
        #expect(hidden.items.isEmpty)
        let shown = try await repository.searchFoods(FoodSearchQuery(text: "ARACHIDE", includeIncompatible: true))
        #expect(shown.items.map(\.ciqualCode) == ["15202"])
        #expect(shown.items[0].compatibility.conflicts == [CompatibilityConflict(kind: .allergen, code: "arachides")])
        let custom = try await repository.searchFoods(FoodSearchQuery(text: nil, onlyCustom: true))
        #expect(custom.items.map(\.name.fr) == ["Pancakes protéinés maison"])
        #expect(repository.searchQueries.count == 3)
    }
}
