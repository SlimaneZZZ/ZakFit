import Foundation
import Testing
@testable import ZakFit

// Champ des grammes de la fiche (relecture du 08/12, I1 et I2) : écrit sans séparateur de milliers et relu sans
// perte en français et en anglais, saisie bornée à 2 décimales comme l'API, ligne inchangée gardée telle quelle (RG25).
@MainActor
struct GramsFieldTests {
    private let instant = MealScreenSupport.instant("2026-12-07T10:00:00Z")
    private var clock: FixedClock { FixedClock(instant: instant) }
    private let today = LocalDate("2026-12-07")!

    nonisolated static let locales = ["fr_FR", "en_US"]

    private func makeDetail(
        _ food: FoodDetail,
        initialQuantity: LineQuantity? = nil,
        locale: String,
        repository: FakeFoodRepository = FakeFoodRepository()
    ) -> FoodDetailViewModel {
        FoodDetailViewModel(
            foodID: food.id,
            name: food.name,
            ciqualCode: food.ciqualCode,
            repository: repository,
            session: MealScreenSupport.session(),
            initialQuantity: initialQuantity,
            locale: Locale(identifier: locale)
        )
    }

    // I1 (sonde P1) : 1 500 g s'écrit « 1500 » et se relit 1 500 g, dans les deux langues.
    @Test(arguments: locales)
    func gramsAbove1000RoundTrip(locale: String) throws {
        let identifier = Locale(identifier: locale)
        #expect(NutritionFormat.gramsField(1500, locale: identifier) == "1500")
        #expect(NutritionFormat.gramsField(5000, locale: identifier) == "5000")
        for text in ["1000", "1500", "5000", "999.5", "1234.56", "12.25", "1"] {
            let value = try #require(Decimal(string: text))
            let shown = NutritionFormat.gramsField(value, locale: identifier)
            let parsed = try #require(NutritionFormat.decimal(from: shown), "« \(shown) » n'est pas relu")
            #expect(FoodTestData.same(parsed, value), "« \(shown) » relu \(parsed) au lieu de \(value)")
        }
    }

    @Test func decimalSeparatorFollowsTheLocale() {
        let twelve = Decimal(string: "12.25")!
        #expect(NutritionFormat.gramsField(twelve, locale: Locale(identifier: "fr_FR")) == "12,25")
        #expect(NutritionFormat.gramsField(twelve, locale: Locale(identifier: "en_US")) == "12.25")
        #expect(NutritionFormat.gramsField(Decimal(string: "1234.5")!, locale: Locale(identifier: "fr_FR")) == "1234,5")
    }

    // I1 (sonde P2) : la fiche d'une ligne enregistrée de 1 500 g rend 1 500 g.
    @Test(arguments: locales)
    func editingA1500gLineGivesBack1500g(locale: String) async throws {
        let rice = FakeFoodCatalog.cookedWhiteRice
        let detail = makeDetail(rice, initialQuantity: .grams(1500), locale: locale)
        await detail.load()

        #expect(detail.gramsText == "1500")
        let quantity = try #require(detail.quantity)
        #expect(quantity.hasSameValue(as: .grams(1500)))
        #expect(detail.grams.map { FoodTestData.same($0, 1500) } == true)
    }

    // I1 (sonde P2 bis) : de 990 g, deux « + » donnent 1 000 g puis 1 010 g.
    @Test(arguments: locales)
    func plusPast1000Keeps(locale: String) async throws {
        let rice = FakeFoodCatalog.cookedWhiteRice
        let detail = makeDetail(rice, locale: locale)
        await detail.load()
        detail.setMode(.grams)
        detail.gramsText = "990"

        detail.increment()
        #expect(detail.gramsText == "1000")
        detail.increment()
        #expect(detail.gramsText == "1010")
        #expect(detail.grams.map { FoodTestData.same($0, 1010) } == true)
        detail.decrement()
        #expect(detail.gramsText == "1000")
    }

    // I2 : la saisie s'arrête à 2 décimales, avec la virgule comme avec le point.
    @Test func typingIsLimitedToTwoDecimals() async throws {
        let detail = makeDetail(FakeFoodCatalog.oatFlakes, locale: "fr_FR")
        await detail.load()
        detail.gramsText = "37,555"
        #expect(detail.gramsText == "37,55")
        detail.gramsText = "37.5"
        #expect(detail.gramsText == "37.5")
        detail.gramsText = "12.3456"
        #expect(detail.gramsText == "12.34")
        detail.gramsText = "1500"
        #expect(detail.gramsText == "1500")
        #expect(NutritionFormat.limitingGramsDecimals("0,999") == "0,99")
    }

    // I2 (sonde P3) : une ligne de 12,25 g ouverte puis confirmée sans geste garde sa saisie et ses valeurs figées.
    @Test(arguments: locales)
    func untouchedTwoDecimalLineStaysTheSame(locale: String) async throws {
        let rice = FakeFoodCatalog.cookedWhiteRice
        let grams = try #require(Decimal(string: "12.25"))
        // Valeurs figées volontairement différentes du calcul du jour (18,99 kcal) : RG25.
        let frozen = NutritionTotals(kcal: 20, proteinG: 1, carbsG: 4, fatG: 0)
        let savedLine = FoodTestData.savedLine(rice, quantity: .grams(grams), values: frozen)
        let meal = FoodTestData.meal(.lunch, on: today, lines: [savedLine], at: instant)
        let repository = FakeMealRepository(clock: clock, meals: [meal])
        let editor = MealEditorViewModel(
            meal: meal, mealRepository: repository, foodRepository: FakeFoodRepository(),
            clock: clock, session: MealScreenSupport.session(), locale: Locale(identifier: locale)
        )
        let line = try #require(editor.lines.first)

        let detail = editor.makeFoodDetail(for: line)
        await detail.load()
        #expect(detail.gramsText == (locale == "fr_FR" ? "12,25" : "12.25"))
        let quantity = try #require(detail.quantity)
        #expect(editor.setQuantity(quantity, forLine: line.id, food: try #require(detail.food)))

        let after = try #require(editor.lines.first)
        #expect(after.quantity == savedLine.quantity)
        #expect(after.values == frozen)
        #expect(editor.totals == frozen)
        #expect(!editor.hasChanges)
        #expect(editor.draft.lines == [MealLineInput(id: savedLine.id, foodID: rice.id, quantity: savedLine.quantity)])

        // Le PUT renvoie la même saisie : le faux dépôt, comme l'API, garde la ligne sans la recalculer.
        #expect(await editor.save())
        let stored = try await repository.meal(id: meal.id)
        #expect(stored.lines.first?.values == frozen)
    }

    // I2 : le total en direct est celui de l'API, qui arrondit les grammes à 2 décimales avant le calcul.
    @Test func liveTotalEqualsTheAPI() async throws {
        let oat = FakeFoodCatalog.oatFlakes
        let detail = makeDetail(oat, locale: "fr_FR")
        await detail.load()
        detail.setMode(.grams)
        detail.gramsText = "37,555"
        let quantity = try #require(detail.quantity)
        #expect(quantity.hasSameValue(as: .grams(Decimal(string: "37.55")!)))
        #expect(detail.totals == oat.per100g.line(grams: Decimal(string: "37.55")!))

        let repository = FakeMealRepository(clock: clock, meals: [])
        let editor = MealEditorViewModel(
            mealType: .breakfast, eatenOn: today, mealRepository: repository, foodRepository: FakeFoodRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        #expect(editor.addLine(food: oat, quantity: quantity))
        // Saisie arrivée sans la borne (3 décimales) : l'éditeur arrondit comme l'API, 37,555 → 37,56 g.
        #expect(editor.addLine(food: FakeFoodCatalog.cookedWhiteRice, quantity: .grams(Decimal(string: "37.555")!)))
        #expect(FoodTestData.same(editor.lines[1].grams, Decimal(string: "37.56")!))
        let live = editor.totals

        #expect(await editor.save())
        let meal = try #require(try await repository.meals(on: today).first)
        #expect(FoodTestData.same(meal.totals.kcal, live.kcal))
        #expect(FoodTestData.same(meal.totals.proteinG, live.proteinG))
        #expect(FoodTestData.same(meal.totals.carbsG, live.carbsG))
        #expect(FoodTestData.same(meal.totals.fatG, live.fatG))
    }

    // M5 : l'unité d'une ligne n'existe plus ; la fiche repart des grammes de la ligne, pas du poids d'une autre unité.
    @Test(arguments: [true, false])
    func missingUnitFallsBackToTheGramsOfTheLine(keepsAnotherUnit: Bool) async throws {
        let banana = FakeFoodCatalog.banana
        let removed = banana.portions[0]
        let savedLine = FoodTestData.savedLine(banana, quantity: .units(portionID: removed.id, count: 2))
        let changed = FoodTestData.copy(banana, id: banana.id, portions: keepsAnotherUnit ? [banana.portions[1]] : [])
        let meal = FoodTestData.meal(.snack, on: today, lines: [savedLine], at: instant)
        let editor = MealEditorViewModel(
            meal: meal, mealRepository: FakeMealRepository(clock: clock, meals: [meal]),
            foodRepository: FakeFoodRepository(foods: [changed]),
            clock: clock, session: MealScreenSupport.session(), locale: Locale(identifier: "fr_FR")
        )
        let line = try #require(editor.lines.first)

        let detail = editor.makeFoodDetail(for: line)
        await detail.load()

        #expect(detail.mode == .grams)
        #expect(detail.gramsText == NutritionFormat.gramsField(removed.grams * 2, locale: Locale(identifier: "fr_FR")))
        let quantity = try #require(detail.quantity)
        #expect(quantity.hasSameValue(as: .grams(savedLine.quantityG)))
    }

    // « 2 × … » : le nombre devant le libellé entier, juste sans accord, dans les deux langues.
    @Test func unitCountKeepsTheWholeLabel() {
        #expect(PortionText.label("1 tranche de pain de mie complet", count: 1) == "1 tranche de pain de mie complet")
        #expect(PortionText.label("1 medium egg", count: 2, locale: Locale(identifier: "en_US")) == "2 × 1 medium egg")
        #expect(PortionText.label("2 cuillères à soupe", count: 3, locale: Locale(identifier: "fr_FR")) == "3 × 2 cuillères à soupe")
        #expect(PortionText.label("1 œuf", count: Decimal(string: "1.5")!, locale: Locale(identifier: "fr_FR")) == "1,5 × 1 œuf")
    }
}
