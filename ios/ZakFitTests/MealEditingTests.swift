import Foundation
import Testing
@testable import ZakFit

// Modifier et supprimer un repas (lot 3) : PUT avec les id gardés, valeurs figées des lignes inchangées (RG25),
// 409 « aliment archivé », suppression qui recharge le jour.
@MainActor
struct MealEditingTests {
    private let instant = MealScreenSupport.instant("2026-12-07T10:00:00Z")
    private var clock: FixedClock { FixedClock(instant: instant) }
    private let today = LocalDate("2026-12-07")!

    // Petit-déjeuner enregistré : une banane aux valeurs figées (99 kcal, pas 103,37 comme le calcul du jour) et un œuf.
    private func savedBreakfast() -> (Meal, bananaLine: MealLine, eggLine: MealLine) {
        let banana = FakeFoodCatalog.banana
        let egg = FakeFoodCatalog.rawEgg
        let bananaLine = FoodTestData.savedLine(
            banana,
            quantity: .units(portionID: banana.portions[0].id, count: 1),
            values: NutritionTotals(kcal: 99, proteinG: 1, carbsG: 20, fatG: 0)
        )
        let eggLine = FoodTestData.savedLine(egg, quantity: .units(portionID: egg.portions[0].id, count: 1))
        return (FoodTestData.meal(.breakfast, on: today, lines: [bananaLine, eggLine], at: instant), bananaLine, eggLine)
    }

    // Oracle : modifier la quantité d'une ligne → total recalculé, l'autre ligne garde ses valeurs (RG25).
    @Test func putKeepsTheIDsAndTheFrozenValues() async throws {
        let (meal, bananaLine, eggLine) = savedBreakfast()
        let repository = FakeMealRepository(clock: clock, meals: [meal])
        var saved: Meal?
        let editor = MealEditorViewModel(
            meal: meal,
            mealRepository: repository,
            foodRepository: FakeFoodRepository(),
            clock: clock,
            session: MealScreenSupport.session(),
            onSaved: { saved = $0 }
        )
        #expect(editor.isEditingMeal)
        #expect(editor.mealType == .breakfast)
        #expect(FoodTestData.same(editor.totals.kcal, 169))

        // La fiche de l'œuf donne les valeurs pour 100 g : 2 unités → 100 g, 140 kcal.
        let egg = FakeFoodCatalog.rawEgg
        let eggEditorLine = try #require(editor.lines.first { $0.savedLineID == eggLine.id })
        let detail = editor.makeFoodDetail(for: eggEditorLine)
        await detail.load()
        #expect(detail.quantity == eggLine.quantity)
        detail.increment()
        #expect(editor.setQuantity(try #require(detail.quantity), forLine: eggEditorLine.id, food: try #require(detail.food)))

        // Totaux en direct : banane figée (99) + œuf recalculé (140).
        #expect(FoodTestData.same(editor.totals.kcal, 239))
        #expect(editor.draft.lines == [
            MealLineInput(id: bananaLine.id, foodID: bananaLine.foodID, quantity: bananaLine.quantity),
            MealLineInput(id: eggLine.id, foodID: egg.id, quantity: .units(portionID: egg.portions[0].id, count: 2)),
        ])

        #expect(await editor.save())
        #expect(repository.updateCallCount == 1)
        #expect(repository.createCallCount == 0)
        let stored = try await repository.meal(id: meal.id)
        #expect(stored.id == meal.id)
        #expect(Set(stored.lines.map(\.id)) == [bananaLine.id, eggLine.id])
        let storedBanana = try #require(stored.lines.first { $0.id == bananaLine.id })
        #expect(storedBanana.values == bananaLine.values)
        let storedEgg = try #require(stored.lines.first { $0.id == eggLine.id })
        #expect(storedEgg.quantityG == 100)
        #expect(storedEgg.values.kcal == 140)
        #expect(FoodTestData.same(stored.totals.kcal, 239))
        #expect(saved?.id == meal.id)
    }

    // D1 : un repas ouvert sans geste n'a pas changé ; une quantité modifiée, si.
    @Test func savedMealHasChangesOnlyAfterAnEdit() async throws {
        let (meal, _, eggLine) = savedBreakfast()
        let editor = MealEditorViewModel(
            meal: meal, mealRepository: FakeMealRepository(clock: clock, meals: [meal]), foodRepository: FakeFoodRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        #expect(!editor.hasChanges)

        let line = try #require(editor.lines.first { $0.savedLineID == eggLine.id })
        let detail = editor.makeFoodDetail(for: line)
        await detail.load()
        #expect(editor.setQuantity(try #require(detail.quantity), forLine: line.id, food: try #require(detail.food)))
        #expect(!editor.hasChanges)

        detail.increment()
        #expect(editor.setQuantity(try #require(detail.quantity), forLine: line.id, food: try #require(detail.food)))
        #expect(editor.hasChanges)
    }

    @Test func removedLineIsLeftOutOfThePut() async throws {
        let (meal, bananaLine, eggLine) = savedBreakfast()
        let repository = FakeMealRepository(clock: clock, meals: [meal])
        let editor = MealEditorViewModel(
            meal: meal, mealRepository: repository, foodRepository: FakeFoodRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        let eggEditorLine = try #require(editor.lines.first { $0.savedLineID == eggLine.id })

        editor.removeLine(id: eggEditorLine.id)
        editor.addLine(food: FakeFoodCatalog.cookedWhiteRice, quantity: .grams(100))

        #expect(editor.draft.lines.map(\.id) == [bananaLine.id, nil])
        #expect(await editor.save())
        let stored = try await repository.meal(id: meal.id)
        #expect(stored.lines.count == 2)
        #expect(!stored.lines.contains { $0.id == eggLine.id })
        #expect(FoodTestData.same(stored.totals.kcal, 254))
    }

    // 409 « aliment archivé » : le message s'affiche dans l'éditeur, le brouillon reste.
    @Test func archivedFoodConflictIsShown() async throws {
        let (meal, _, _) = savedBreakfast()
        let archivedRice = FoodTestData.copy(FakeFoodCatalog.cookedWhiteRice, archived: true)
        let repository = FakeMealRepository(clock: clock, foods: FakeFoodCatalog.foods + [archivedRice], meals: [meal])
        let editor = MealEditorViewModel(
            meal: meal, mealRepository: repository, foodRepository: FakeFoodRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        editor.addLine(food: archivedRice, quantity: .grams(100))

        #expect(!(await editor.save()))

        #expect(editor.error == .conflict(reason: .archivedFood))
        #expect(editor.lines.count == 3)
        #expect(String(localized: try #require(editor.error).message).contains("archivé"))
        #expect(try await repository.meal(id: meal.id).lines.count == 2)
    }

    // M2 (relecture du lot 4) : un aliment personnalisé supprimé depuis sa fiche pendant la saisie quitte le brouillon
    // (l'API répondrait 404 « Élément introuvable. »), et l'éditeur dit quelle ligne il a retirée.
    // Une ligne déjà enregistrée du même aliment reste : l'API garde une ligne existante d'un aliment archivé (RG22).
    @Test func deletedFoodLeavesTheDraftAndIsNamed() async throws {
        let (meal, bananaLine, _) = savedBreakfast()
        let repository = FakeMealRepository(clock: clock, meals: [meal])
        let editor = MealEditorViewModel(
            meal: meal, mealRepository: repository, foodRepository: FakeFoodRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        let banana = FakeFoodCatalog.banana
        let rice = FakeFoodCatalog.cookedWhiteRice
        editor.addLine(food: rice, quantity: .grams(100))
        editor.addLine(food: banana, quantity: .grams(50))
        #expect(editor.lines.count == 4)

        editor.foodWasDeleted(id: rice.id, name: rice.name)
        #expect(!editor.lines.contains { $0.foodID == rice.id })
        #expect(editor.removedDeletedFoods == [rice.name])

        // Banane : la ligne ajoutée part, la ligne enregistrée reste.
        editor.foodWasDeleted(id: banana.id, name: banana.name)
        #expect(editor.lines.filter { $0.foodID == banana.id }.map(\.savedLineID) == [bananaLine.id])
        #expect(editor.removedDeletedFoods == [rice.name, banana.name])

        // Un aliment absent du brouillon ne change rien et n'est pas signalé.
        editor.foodWasDeleted(id: FakeFoodCatalog.oatFlakes.id, name: FakeFoodCatalog.oatFlakes.name)
        #expect(editor.removedDeletedFoods.count == 2)

        #expect(await editor.save())
        #expect(editor.error == nil)
        #expect(try await repository.meal(id: meal.id).lines.count == 2)
    }

    // M2, nouveau repas : la seule ligne part, le repas vide ne s'enregistre pas (aucun 404 envoyé).
    @Test func deletedFoodEmptiesANewDraft() async {
        let repository = FakeMealRepository(clock: clock, meals: [])
        let editor = MealEditorViewModel(
            mealType: .lunch, eatenOn: today, mealRepository: repository, foodRepository: FakeFoodRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        let rice = FakeFoodCatalog.cookedWhiteRice
        editor.addLine(food: rice, quantity: .grams(100))

        editor.foodWasDeleted(id: rice.id, name: rice.name)
        #expect(editor.lines.isEmpty)
        #expect(editor.removedDeletedFoods == [rice.name])
        #expect(!editor.canSave)
        #expect(!(await editor.save()))
        #expect(repository.createCallCount == 0)
    }

    // Oracle : supprimer → le repas disparaît du jour, rechargé depuis le dépôt.
    @Test func deletingAMealReloadsTheDay() async throws {
        let (meal, _, _) = savedBreakfast()
        let rice = FoodTestData.savedLine(FakeFoodCatalog.cookedWhiteRice, quantity: .grams(150))
        let lunch = FoodTestData.meal(.lunch, on: today, lines: [rice], at: instant)
        let repository = FakeMealRepository(clock: clock, meals: [meal, lunch])
        let viewModel = MealsViewModel(
            dayRepository: repository, mealRepository: repository, foodRepository: FakeFoodRepository(),
            favoriteRepository: FakeFavoriteMealRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        await viewModel.load()
        #expect(FoodTestData.same(try #require(viewModel.summary).consumedKcal, meal.totals.kcal + lunch.totals.kcal))

        #expect(await viewModel.delete(meal))

        #expect(repository.deleteCallCount == 1)
        #expect(viewModel.sections.first { $0.mealType == .breakfast }?.meals.isEmpty == true)
        #expect(FoodTestData.same(try #require(viewModel.summary).consumedKcal, lunch.totals.kcal))
        await #expect(throws: AppError.notFound) { try await repository.meal(id: meal.id) }
        #expect(viewModel.deletingMealID == nil)
    }

    @Test func failedDeletionKeepsTheMealAndShowsTheError() async {
        let (meal, _, _) = savedBreakfast()
        let repository = FakeMealRepository(clock: clock, meals: [meal])
        let viewModel = MealsViewModel(
            dayRepository: repository, mealRepository: repository, foodRepository: FakeFoodRepository(),
            favoriteRepository: FakeFavoriteMealRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        await viewModel.load()
        repository.setFailure(.network)

        #expect(!(await viewModel.delete(meal)))

        #expect(viewModel.actionError == .network)
        #expect(viewModel.sections.first { $0.mealType == .breakfast }?.meals.count == 1)
    }

    @Test func editingFromTheDayReloadsIt() async throws {
        let (meal, bananaLine, _) = savedBreakfast()
        let repository = FakeMealRepository(clock: clock, meals: [meal])
        let viewModel = MealsViewModel(
            dayRepository: repository, mealRepository: repository, foodRepository: FakeFoodRepository(),
            favoriteRepository: FakeFavoriteMealRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        await viewModel.load()
        let editor = viewModel.makeEditor(for: meal)
        let banana = try #require(editor.lines.first { $0.savedLineID == bananaLine.id })
        editor.removeLine(id: banana.id)

        #expect(await editor.save())

        #expect(repository.updateCallCount == 1)
        #expect(FoodTestData.same(try #require(viewModel.summary).consumedKcal, 70))
    }

    // Figma (Meals 23:123) : les cartes vides passent après les repas du jour.
    @Test func emptyCardsComeAfterTheMeals() async {
        let (meal, _, _) = savedBreakfast()
        let snack = FoodTestData.meal(.snack, on: today, lines: [FoodTestData.savedLine(FakeFoodCatalog.banana, quantity: .grams(100))], at: instant)
        let repository = FakeMealRepository(clock: clock, meals: [meal, snack])
        let viewModel = MealsViewModel(
            dayRepository: repository, mealRepository: repository, foodRepository: FakeFoodRepository(),
            favoriteRepository: FakeFavoriteMealRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        await viewModel.load()

        #expect(viewModel.displayedSections.map(\.mealType) == [.breakfast, .snack, .lunch, .dinner])
        #expect(viewModel.sections.map(\.mealType) == [.breakfast, .lunch, .dinner, .snack])
    }
}
