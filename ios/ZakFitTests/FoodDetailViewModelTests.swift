import Foundation
import Testing
@testable import ZakFit

// Fiche d'un aliment (lot 3) : quantité en grammes ou en unités, valeurs comme l'API, puces.
@MainActor
struct FoodDetailViewModelTests {
    private func makeDetail(_ food: FoodDetail, initialQuantity: LineQuantity? = nil, repository: FakeFoodRepository = FakeFoodRepository()) -> FoodDetailViewModel {
        FoodDetailViewModel(
            foodID: food.id,
            name: food.name,
            ciqualCode: food.ciqualCode,
            repository: repository,
            session: MealScreenSupport.session(),
            initialQuantity: initialQuantity
        )
    }

    // Oracle : œuf, 2 unités de 50 g → ligne de 100 g et 140 kcal.
    @Test func eggInUnits() async throws {
        let egg = FakeFoodCatalog.rawEgg
        let detail = makeDetail(egg)
        await detail.load()

        // Un aliment qui a des unités s'ouvre sur 1 unité (Figma).
        #expect(detail.mode == .units)
        #expect(detail.grams == 50)
        detail.increment()

        let portion = try #require(egg.portions.first)
        #expect(detail.unitCount == 2)
        #expect(detail.grams == 100)
        #expect(detail.totals?.kcal == 140)
        #expect(detail.quantity == .units(portionID: portion.id, count: 2))
        // Forme neutre, juste sans accord du pluriel : le nombre devant le libellé entier.
        #expect(PortionText.label(portion.label.fr, count: 2) == "2 × 1 œuf moyen (calibre US « large »)")
        #expect(PortionText.label(portion.label.fr, count: 1) == "1 œuf moyen (calibre US « large »)")

        // L'éditeur reçoit la saisie en unités, et la ligne vaut 100 g et 140 kcal.
        let editor = MealEditorViewModel(
            mealType: .breakfast,
            eatenOn: LocalDate("2026-12-07")!,
            mealRepository: FakeMealRepository(clock: FixedClock(instant: MealScreenSupport.instant("2026-12-07T10:00:00Z")), meals: []),
            foodRepository: FakeFoodRepository(),
            clock: FixedClock(instant: MealScreenSupport.instant("2026-12-07T10:00:00Z")),
            session: MealScreenSupport.session()
        )
        #expect(editor.addLine(food: try #require(detail.food), quantity: try #require(detail.quantity)))
        let line = try #require(editor.lines.first)
        #expect(line.grams == 100)
        #expect(line.values.kcal == 140)
        #expect(editor.draft.lines == [MealLineInput(foodID: egg.id, quantity: .units(portionID: portion.id, count: 2))])
        #expect(await editor.save())
    }

    @Test func gramsWithStepsOfTenAndBounds() async {
        let rice = FakeFoodCatalog.cookedWhiteRice
        let detail = makeDetail(rice)
        await detail.load()

        // Sans unité : 100 g par défaut.
        #expect(detail.mode == .grams)
        #expect(detail.portions.isEmpty)
        #expect(detail.grams == 100)
        #expect(detail.totals?.kcal == 155)
        detail.increment()
        #expect(detail.gramsText == "110")
        detail.gramsText = "105"
        detail.decrement()
        #expect(detail.gramsText == "100")

        detail.gramsText = "0"
        #expect(detail.grams == nil)
        #expect(detail.quantity == nil)
        detail.gramsText = "5001"
        #expect(detail.quantity == nil)
        detail.gramsText = "5000"
        #expect(!detail.canIncrement)
        #expect(detail.quantity == .grams(5000))
    }

    @Test func switchingModesKeepsTheQuantity() async throws {
        let bread = FakeFoodCatalog.wholemealSandwichBread
        let detail = makeDetail(bread)
        await detail.load()
        detail.increment()
        #expect(detail.grams == 64)

        detail.setMode(.grams)
        #expect(detail.gramsText == "64")
        #expect(detail.quantity == .grams(64))

        detail.gramsText = "100"
        detail.setMode(.units)
        // 100 / 32 = 3,125 → 3 tranches.
        #expect(detail.unitCount == 3)
        #expect(detail.grams == 96)
    }

    @Test func existingLineOpensOnItsQuantity() async throws {
        let banana = FakeFoodCatalog.banana
        let small = banana.portions[1]
        let detail = makeDetail(banana, initialQuantity: .units(portionID: small.id, count: 2))
        await detail.load()

        #expect(detail.isEditingLine)
        #expect(detail.selectedPortion == small)
        #expect(detail.grams == small.grams * 2)

        let inGrams = makeDetail(banana, initialQuantity: .grams(150))
        await inGrams.load()
        #expect(inGrams.mode == .grams)
        #expect(inGrams.quantity == .grams(150))
    }

    @Test func chipsShowAllergensAndTheConflictOfTheProfile() async throws {
        let peanut = makeDetail(FakeFoodCatalog.peanutButter)
        await peanut.load()
        #expect(peanut.chips == [AllergenChipItem(text: "Arachides · ton allergie", kind: .alert)])

        let bread = makeDetail(FakeFoodCatalog.wholemealSandwichBread)
        await bread.load()
        // Libellé court « Gluten » (pas « Céréales contenant du gluten »), et aucune puce « Végétarien » déduite.
        #expect(bread.chips == [
            AllergenChipItem(text: "Gluten", kind: .allergen),
            AllergenChipItem(text: "Contient de l'alcool", kind: .notice),
        ])

        let ham = makeDetail(FakeFoodCatalog.curedHam)
        await ham.load()
        #expect(ham.chips == [AllergenChipItem(text: "Porc · ton régime sans porc", kind: .alert)])
    }

    @Test func allergenLabelsAreShort() {
        #expect(AllergenLabel.text(code: "gluten") == "Gluten")
        #expect(AllergenLabel.text(code: "lait") == "Lait")
        #expect(AllergenLabel.text(code: "fruits_a_coque") == "Fruits à coque")
        // Code inconnu de l'app : le nom de l'API.
        #expect(AllergenLabel.text(code: "nouveau", name: LocalizedName(fr: "Nouvel allergène", en: nil)) == "Nouvel allergène")
    }

    @Test func loadErrorIsShown() async {
        let detail = makeDetail(FakeFoodCatalog.rawEgg, repository: FakeFoodRepository(failure: .notFound))
        await detail.load()
        #expect(detail.state == .failed(.notFound))
        #expect(detail.quantity == nil)
    }
}
