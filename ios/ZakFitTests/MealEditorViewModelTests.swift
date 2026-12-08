import Foundation
import Testing
@testable import ZakFit

@MainActor
struct MealEditorViewModelTests {
    private let clock = FixedClock(instant: MealScreenSupport.instant("2026-12-07T10:00:00Z"))
    private let today = LocalDate("2026-12-07")!

    private func makeEditor(
        repository: FakeMealRepository? = nil,
        eatenOn: LocalDate? = nil,
        onSaved: @escaping @MainActor (Meal) async -> Void = { _ in }
    ) -> (MealEditorViewModel, FakeMealRepository) {
        let repository = repository ?? FakeMealRepository(clock: clock, meals: [])
        let editor = MealEditorViewModel(
            mealType: .lunch,
            eatenOn: eatenOn ?? today,
            mealRepository: repository,
            foodRepository: FakeFoodRepository(),
            clock: clock,
            session: MealScreenSupport.session(),
            onSaved: onSaved
        )
        return (editor, repository)
    }

    // Totaux en direct = formule de l'API : valeur pour 100 g × grammes / 100, arrondie à 2 décimales par ligne, puis somme.
    @Test func liveTotalsFollowTheAPIFormula() async throws {
        let (editor, repository) = makeEditor()
        let egg = FakeFoodCatalog.rawEgg
        let oat = FakeFoodCatalog.oatFlakes
        editor.addLine(food: egg, quantity: .grams(15))
        editor.addLine(food: oat, quantity: .grams(Decimal(string: "37.5")!))

        // Œuf, 15 g : lipides 9,83 × 15 / 100 = 1,4745 → 1,47. Flocons, 37,5 g : 369 × 0,375 = 138,375 → 138,38.
        #expect(editor.lines[0].values.fatG == Decimal(string: "1.47"))
        #expect(editor.lines[1].values.kcal == Decimal(string: "138.38"))
        let expected = NutritionTotals(
            kcal: Decimal(string: "21")! + Decimal(string: "138.38")!,
            proteinG: Decimal(string: "1.92")! + Decimal(string: "4.28")!,
            carbsG: Decimal(string: "0.01")! + Decimal(string: "21.64")!,
            fatG: Decimal(string: "1.47")! + Decimal(string: "2.93")!
        )
        #expect(editor.totals == expected)

        // Le faux dépôt calcule comme l'API : le repas enregistré a les mêmes totaux.
        #expect(await editor.save())
        let meal = try #require(try await repository.meals(on: today).first)
        #expect(meal.totals == expected)
    }

    @Test func changingOrRemovingALineUpdatesTheTotals() throws {
        let (editor, _) = makeEditor()
        let rice = FakeFoodCatalog.cookedWhiteRice
        editor.addLine(food: rice, quantity: .grams(100))
        let line = try #require(editor.lines.first)
        #expect(editor.totals.kcal == 155)

        #expect(editor.setQuantity(.grams(200), forLine: line.id, food: rice))
        #expect(editor.totals.kcal == 310)

        editor.removeLine(id: line.id)
        #expect(editor.totals == .zero)
        #expect(!editor.canSave)
    }

    @Test func gramsOutsideTheRulesAreRefused() {
        let (editor, _) = makeEditor()
        let banana = FakeFoodCatalog.banana
        #expect(!editor.addLine(food: banana, quantity: .grams(0)))
        #expect(!editor.addLine(food: banana, quantity: .grams(Decimal(string: "0.5")!)))
        #expect(!editor.addLine(food: banana, quantity: .grams(5001)))
        #expect(editor.lines.isEmpty)
        #expect(editor.addLine(food: banana, quantity: .grams(5000)))
    }

    @Test func dayIsTodayOrPastNeverFuture() {
        let (editor, _) = makeEditor(eatenOn: LocalDate("2026-12-09")!)
        #expect(editor.eatenOn == today)

        editor.setDay(LocalDate("2026-12-01")!)
        #expect(editor.eatenOn == LocalDate("2026-12-01"))

        editor.setDay(LocalDate("2026-12-08")!)
        #expect(editor.eatenOn == today)
    }

    @Test func saveSendsTheDraftAndCallsBack() async throws {
        var savedMeals: [Meal] = []
        let (editor, repository) = makeEditor(onSaved: { savedMeals.append($0) })
        editor.mealType = .snack
        editor.addLine(food: FakeFoodCatalog.banana, quantity: .grams(150))

        #expect(editor.draft == MealDraft(mealType: .snack, eatenOn: today, lines: [
            MealLineInput(foodID: FakeFoodCatalog.banana.id, quantity: .grams(150)),
        ]))
        #expect(await editor.save())

        #expect(repository.createCallCount == 1)
        let meal = try #require(savedMeals.first)
        #expect(meal.mealType == .snack)
        #expect(meal.origin == .manual)
        #expect(meal.totals == editor.totals)
    }

    @Test func emptyMealIsNotSent() async {
        let (editor, repository) = makeEditor()

        #expect(!editor.canSave)
        #expect(!(await editor.save()))
        #expect(repository.createCallCount == 0)
    }

    // D1 : « Fermer » ne demande « Abandonner ce repas ? » que si le brouillon s'écarte de la saisie de départ.
    @Test func newMealHasChangesOnlyWhenTheDraftMoves() throws {
        let (editor, _) = makeEditor()
        #expect(!editor.hasChanges)

        editor.addLine(food: FakeFoodCatalog.banana, quantity: .grams(150))
        #expect(editor.hasChanges)
        editor.removeLine(id: try #require(editor.lines.first).id)
        #expect(!editor.hasChanges)

        editor.mealType = .dinner
        #expect(editor.hasChanges)
        editor.mealType = .lunch
        #expect(!editor.hasChanges)

        editor.setDay(LocalDate("2026-12-05")!)
        #expect(editor.hasChanges)
    }

    @Test func errorStaysInTheEditorWithTheDraft() async {
        let repository = FakeMealRepository(clock: clock, meals: [], failure: .conflict(reason: .archivedFood))
        var called = false
        let (editor, _) = makeEditor(repository: repository, onSaved: { _ in called = true })
        editor.addLine(food: FakeFoodCatalog.banana, quantity: .grams(150))

        #expect(!(await editor.save()))

        #expect(editor.error == .conflict(reason: .archivedFood))
        #expect(editor.lines.count == 1)
        #expect(!called)
        #expect(!editor.isSaving)
    }
}
