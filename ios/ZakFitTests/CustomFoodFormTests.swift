import Foundation
import Testing
@testable import ZakFit

// Aliment personnalisé (lot 4) : contrôle RG18 en direct aux bornes de l'API (FoodService.apply), étiquettes en
// cascade (porc ⇒ viande ⇒ produit animal), unité, raison d'un 400, suppression depuis la fiche (RG22).
@MainActor
struct CustomFoodFormTests {
    private func makeForm(_ repository: FakeFoodRepository = FakeFoodRepository()) -> CustomFoodFormViewModel {
        CustomFoodFormViewModel(repository: repository, session: MealScreenSupport.session(), languageCode: "fr")
    }

    private func fill(_ form: CustomFoodFormViewModel, name: String = "Pancakes protéinés maison", _ kcal: String, _ protein: String, _ carbs: String, _ fat: String) {
        form.name = name
        form.kcalText = kcal
        form.proteinText = protein
        form.carbsText = carbs
        form.fatText = fat
    }

    // Oracle : 220 / 18 / 25 / 5 est accepté (4 × 18 + 4 × 25 + 9 × 5 = 217, proche des 220).
    @Test func coherentFoodIsAcceptedAndCreated() async throws {
        let repository = FakeFoodRepository()
        let form = makeForm(repository)
        await form.loadReferences()
        fill(form, "220", "18", "25", "5")

        let check = try #require(form.energyCheck)
        #expect(check.isConsistent)
        #expect(FoodTestData.same(check.computed, 217))
        #expect(FoodTestData.same(check.declared, 220))
        #expect(!check.includesFiber && !check.includesAlcohol)
        #expect(form.canSave)

        let food = try #require(await form.save())
        #expect(food.isCustom)
        #expect(food.ciqualCode == nil)
        #expect(food.compatibility.status == .unverified)
        #expect(food.compatibility.notices == [.labelsNotVerified])
        let draft = try #require(repository.createdDrafts.first)
        #expect(FoodTestData.same(draft.kcal, 220) && FoodTestData.same(draft.protein, 18) && FoodTestData.same(draft.carbs, 25) && FoodTestData.same(draft.fat, 5))
        #expect(draft.fiber == nil && draft.alcohol == nil && draft.portion == nil)
    }

    // Oracle : 500 / 18 / 25 / 5 est refusé avant l'envoi, avec l'explication (écart toléré de 100 kcal).
    @Test func incoherentFoodIsRefusedBeforeSending() async throws {
        let repository = FakeFoodRepository()
        let form = makeForm(repository)
        fill(form, "500", "18", "25", "5")

        let check = try #require(form.energyCheck)
        #expect(!check.isConsistent)
        #expect(FoodTestData.same(check.computed, 217))
        #expect(FoodTestData.same(check.tolerance, 100))
        #expect(form.draft == nil)
        #expect(!form.canSave)
        #expect(await form.save() == nil)
        #expect(repository.createdDrafts.isEmpty)
    }

    // Bornes exactes de l'API : énergie 0 à 900, chaque macro 0 à 100, somme ≤ 100, écart ≤ max(20 kcal, 20 %).
    @Test(arguments: [
        // Écart de 20 kcal tout juste (100 déclarées, 80 calculées) : accepté.
        ("100", "20", "0", "0", true),
        // 20,01 kcal d'écart sous 100 kcal : refusé.
        ("100", "19.9975", "0", "0", false),
        // 20 % de 300 = 60 kcal : accepté à 240 calculées, refusé à 239,96.
        ("300", "60", "0", "0", true),
        ("300", "59.99", "0", "0", false),
        // 900 kcal (100 g de lipides) : borne haute.
        ("900", "0", "0", "100", true),
        ("0", "0", "0", "0", true),
    ])
    func energyBounds(kcal: String, protein: String, carbs: String, fat: String, accepted: Bool) {
        let form = makeForm()
        fill(form, kcal, protein, carbs, fat)

        #expect((form.draft != nil) == accepted)
        #expect(form.energyCheck?.isConsistent == accepted)
    }

    // Relecture M5 : l'énergie calculée s'affiche à 2 décimales. Avant, 79,99 s'affichait « 80 », à 20 kcal des 100
    // saisies, soit pile l'écart toléré, alors que le contrôle refuse.
    @Test func computedEnergyShowsTwoDecimalsSoTheRefusalReadsRight() throws {
        let form = makeForm()
        fill(form, "100", "19.9975", "0", "0")
        let check = try #require(form.energyCheck)
        #expect(!check.isConsistent)

        let french = EnergyCheckFormat.computed(check, locale: Locale(identifier: "fr_FR"))
        #expect(french == "79,99")
        #expect(!french.hasPrefix("80"))
        #expect(EnergyCheckFormat.computed(check, locale: Locale(identifier: "en_US")) == "79.99")

        // Valeur ronde : pas de décimales inutiles (217, et non « 217,00 »).
        fill(form, "220", "18", "25", "5")
        let round = try #require(form.energyCheck)
        #expect(EnergyCheckFormat.computed(round, locale: Locale(identifier: "fr_FR")) == "217")
    }

    // Si l'arrondi à 2 décimales faisait paraître l'écart toléré (79,9996 → « 80 »), le chiffre garde ses 4 décimales.
    @Test func computedEnergyKeepsFourDecimalsWhenTwoWouldHideTheGap() throws {
        let form = makeForm()
        fill(form, "100", "19.9999", "0", "0")
        let check = try #require(form.energyCheck)
        #expect(!check.isConsistent)
        #expect(EnergyCheckFormat.computed(check, locale: Locale(identifier: "fr_FR")) == "79,9996")
    }

    // Relecture m1 : la saisie et l'écart toléré, arrondis à 1 décimale, faisaient lire le contraire du verdict.
    // 100,04 / 20 / 0 / 0 : 80 calculées, 20,008 tolérées, écart de 20,04 → refus. Avant : « 80 », « 100 », « 20 ».
    @Test func refusalNeverReadsAsAWithinToleranceGap() throws {
        let form = makeForm()
        fill(form, "100.04", "20", "0", "0")
        let check = try #require(form.energyCheck)
        #expect(!check.isConsistent)

        let french = EnergyCheckFormat.values(check, locale: Locale(identifier: "fr_FR"))
        #expect(french == EnergyCheckFormat.Shown(declared: "100,04", computed: "80", tolerance: "20,01"))
        let english = EnergyCheckFormat.values(check, locale: Locale(identifier: "en_US"))
        #expect(english == EnergyCheckFormat.Shown(declared: "100.04", computed: "80", tolerance: "20.01"))
        #expect(Self.readsConsistent(english) == false)
    }

    // Cas inverse : 99,96 saisies, 79,99 calculées (19,9975 g de protéines), écart de 19,97 → accepté.
    // Avant : « proche des 100 », alors que 100 − 79,99 = 20,01.
    @Test func acceptanceNeverReadsAsAnOutOfToleranceGap() throws {
        let form = makeForm()
        fill(form, "99.96", "19.9975", "0", "0")
        let check = try #require(form.energyCheck)
        #expect(check.isConsistent)

        let french = EnergyCheckFormat.values(check, locale: Locale(identifier: "fr_FR"))
        #expect(french.declared == "99,96")
        #expect(french.computed == "79,99")
        let english = EnergyCheckFormat.values(check, locale: Locale(identifier: "en_US"))
        #expect(english.declared == "99.96")
        #expect(english.computed == "79.99")
        #expect(Self.readsConsistent(english) == true)
    }

    // Ce que lit l'utilisateur : |saisi − calculé| ≤ écart toléré, sur les chiffres affichés (format anglais).
    private static func readsConsistent(_ shown: EnergyCheckFormat.Shown) -> Bool? {
        let english = Locale(identifier: "en_US")
        guard let declared = Decimal(string: shown.declared, locale: english),
              let computed = Decimal(string: shown.computed, locale: english),
              let tolerance = Decimal(string: shown.tolerance, locale: english) else { return nil }
        return abs(declared - computed) <= tolerance
    }

    @Test func valuesOutOfRangeAreExplained() {
        let form = makeForm()
        fill(form, "900.01", "100.01", "-1", "abc")

        #expect(form.problem(for: .kcal) != nil)
        #expect(form.problem(for: .protein) != nil)
        #expect(form.problem(for: .carbs) != nil)
        #expect(form.problem(for: .fat) != nil)
        #expect(form.energyCheck == nil)
        #expect(form.draft == nil)

        fill(form, "900", "100", "0", "0")
        #expect(form.problem(for: .kcal) == nil)
        #expect(form.problem(for: .protein) == nil)
    }

    // Somme des macronutriments au-delà de 100 g : refusée, même si l'énergie colle.
    @Test func macroSumAbove100IsRefused() {
        let form = makeForm()
        fill(form, "700", "50", "40", "11")

        #expect(form.macroSumTooHigh)
        #expect(form.energyCheck == nil)
        #expect(form.draft == nil)

        fill(form, "455", "50", "39", "11")
        #expect(!form.macroSumTooHigh)
        #expect(form.draft != nil)
    }

    // Fibres et alcool comptent dans l'énergie (2 et 7 kcal par gramme) ; 0,5 g d'alcool impose l'étiquette.
    @Test func fiberAndAlcoholCountAndAlcoholForcesItsLabel() throws {
        let form = makeForm()
        fill(form, "100", "0", "0", "0")
        form.fiberText = "10"
        form.alcoholText = "11,43"

        let check = try #require(form.energyCheck)
        #expect(check.includesFiber && check.includesAlcohol)
        #expect(FoodTestData.same(check.computed, Decimal(string: "100.01")!))
        #expect(form.alcoholLabelRequired)
        #expect(form.containsAlcohol)
        #expect(try #require(form.draft).containsAlcohol)

        form.alcoholText = "0,49"
        #expect(!form.alcoholLabelRequired)
        #expect(!form.containsAlcohol)
    }

    // Cascade : porc ⇒ viande ⇒ produit animal ; retirer le produit animal retire la viande et le porc.
    // M4 (relecture du lot 4) : le seuil de l'alcool se compare après l'arrondi à 4 décimales de l'API
    // (FoodService.apply). 0,49995 g devient 0,5 g : l'étiquette est imposée, comme l'API l'exigerait (400 sinon).
    @Test(arguments: [
        ("0,49995", true),
        ("0.49995", true),
        ("0,5", true),
        ("0,49994", false),
        ("0,4999", false),
    ])
    func alcoholThresholdUsesTheAPIRounding(alcohol: String, required: Bool) throws {
        let form = makeForm()
        // 3 kcal déclarées, 3,5 calculées : l'énergie colle (écart toléré de 20 kcal).
        fill(form, "3", "0", "0", "0")
        form.alcoholText = alcohol

        #expect(form.alcoholLabelRequired == required)
        #expect(form.containsAlcohol == required)
        if required {
            #expect(try #require(form.draft).containsAlcohol)
        }
    }

    @Test func labelsCascade() throws {
        let form = makeForm()
        form.setPork(true)
        #expect(form.containsPork && form.containsMeat && form.containsAnimalProduct)

        form.setMeat(false)
        #expect(!form.containsMeat && !form.containsPork && form.containsAnimalProduct)

        form.setMeat(true)
        #expect(form.containsMeat && form.containsAnimalProduct && !form.containsPork)

        form.setAnimalProduct(false)
        #expect(!form.containsAnimalProduct && !form.containsMeat && !form.containsPork)

        fill(form, "220", "18", "25", "5")
        form.setPork(true)
        let draft = try #require(form.draft)
        #expect(draft.containsPork && draft.containsMeat && draft.containsAnimalProduct)
    }

    @Test func nameAndPortionBounds() throws {
        let form = makeForm()
        fill(form, name: String(repeating: "œ", count: 150), "220", "18", "25", "5")
        #expect(form.draft != nil)
        form.name = String(repeating: "œ", count: 151)
        #expect(form.problem(for: .name) != nil)
        #expect(form.draft == nil)
        form.name = "   "
        #expect(form.draft == nil)
        form.name = "Pancake"

        form.portionLabel = "1 pancake"
        #expect(form.problem(for: .portionGrams) != nil)
        #expect(form.draft == nil)
        form.portionGramsText = "0"
        #expect(form.problem(for: .portionGrams) != nil)
        form.portionGramsText = "2000,01"
        #expect(form.problem(for: .portionGrams) != nil)
        form.portionGramsText = "2000"
        #expect(form.problem(for: .portionGrams) == nil)
        form.portionGramsText = "40"
        #expect(try #require(form.draft).portion == CustomFoodPortion(label: "1 pancake", grams: 40))

        form.portionLabel = ""
        #expect(form.problem(for: .portionLabel) != nil)
        #expect(form.draft == nil)
    }

    @Test func allergensAndGroupAreSent() async throws {
        let repository = FakeFoodRepository()
        let form = makeForm(repository)
        await form.loadReferences()
        fill(form, "220", "18", "25", "5")
        let gluten = try #require(FakeFoodCatalog.allergens.first { $0.code == "gluten" })
        let milk = try #require(FakeFoodCatalog.allergens.first { $0.code == "lait" })
        form.toggleAllergen(gluten.id)
        form.toggleAllergen(milk.id)
        form.foodGroupID = FakeFoodCatalog.foodGroups[2].id

        #expect(Set(form.selectedAllergens.map(\.code)) == ["gluten", "lait"])
        let food = try #require(await form.save())
        #expect(Set(food.allergens.map(\.code)) == ["gluten", "lait"])
        #expect(food.foodGroup == FakeFoodCatalog.foodGroups[2])

        form.toggleAllergen(milk.id)
        #expect(form.selectedAllergens.map(\.code) == ["gluten"])
    }

    // Un 400 qui passe quand même : la raison de l'API s'affiche, la saisie reste.
    @Test func apiReasonIsShownOnRefusal() async throws {
        let repository = FakeFoodRepository(failure: .validation(reason: "Un aliment qui contient du porc contient de la viande."))
        let form = makeForm(repository)
        fill(form, "220", "18", "25", "5")

        #expect(await form.save() == nil)
        let message = try #require(form.submitError)
        #expect(String(localized: message) == "Un aliment qui contient du porc contient de la viande.")
        #expect(form.kcalText == "220")
    }

    // Relecture M5 : en anglais, la raison française d'un 400 est remplacée par le message du catalogue.
    @Test func apiReasonIsReplacedInEnglish() async throws {
        let refusal = AppError.validation(reason: "Un aliment qui contient du porc contient de la viande.")
        let form = CustomFoodFormViewModel(
            repository: FakeFoodRepository(failure: refusal), session: MealScreenSupport.session(), languageCode: "en"
        )
        fill(form, "220", "18", "25", "5")
        #expect(await form.save() == nil)
        var message = try #require(form.submitError)
        message.locale = Locale(identifier: "en")
        #expect(String(localized: message) == "Some information isn't valid. Check it and try again.")

        var french = CustomFoodFormViewModel.submitMessage(for: refusal, languageCode: "fr")
        french.locale = Locale(identifier: "en")
        #expect(String(localized: french) == "Un aliment qui contient du porc contient de la viande.")
        // Sans raison, le message du catalogue, dans les deux langues.
        #expect(String(localized: CustomFoodFormViewModel.submitMessage(for: .validation(reason: nil), languageCode: "fr")) == String(localized: AppError.validation(reason: nil).message))
    }

    // Suppression depuis la fiche : `deleted` s'il ne sert à rien, `archived` s'il sert déjà ; jamais pour un aliment de base.
    @Test func deletionFromTheDetailGivesTheOutcome() async throws {
        let repository = FakeFoodRepository()
        let created = try #require(await {
            let form = makeForm(repository)
            fill(form, "220", "18", "25", "5")
            return await form.save()
        }())
        let session = MealScreenSupport.session()

        let detail = FoodDetailViewModel(foodID: created.id, name: created.name, ciqualCode: nil, repository: repository, session: session)
        await detail.load()
        #expect(detail.canDelete)
        await detail.deleteFood()
        #expect(detail.deletionOutcome == .deleted)
        #expect(try await repository.searchFoods(FoodSearchQuery(text: "Pancakes", onlyCustom: true)).items.allSatisfy { $0.id != created.id })

        let used = try #require(await {
            let form = makeForm(repository)
            fill(form, name: "Galette maison", "220", "18", "25", "5")
            return await form.save()
        }())
        repository.markUsed(used.id)
        let usedDetail = FoodDetailViewModel(foodID: used.id, name: used.name, ciqualCode: nil, repository: repository, session: session)
        await usedDetail.load()
        await usedDetail.deleteFood()
        #expect(usedDetail.deletionOutcome == .archived)
        #expect(try await repository.food(id: used.id).isArchived)

        let base = FakeFoodCatalog.banana
        let baseDetail = FoodDetailViewModel(foodID: base.id, name: base.name, ciqualCode: base.ciqualCode, repository: repository, session: session)
        await baseDetail.load()
        #expect(!baseDetail.canDelete)
        await baseDetail.deleteFood()
        #expect(repository.deleteCallCount == 2)
    }

    // Relecture M6 : l'alerte du résultat se ferme pour de bon (`deletionOutcome` remis à nil), même sans `onDeleted`.
    @Test func acknowledgedDeletionOutcomeIsCleared() async throws {
        let repository = FakeFoodRepository()
        let created = try #require(await {
            let form = makeForm(repository)
            fill(form, "220", "18", "25", "5")
            return await form.save()
        }())
        let detail = FoodDetailViewModel(
            foodID: created.id, name: created.name, ciqualCode: nil, repository: repository, session: MealScreenSupport.session()
        )
        await detail.load()
        await detail.deleteFood()
        #expect(detail.deletionOutcome == .deleted)

        detail.acknowledgeDeletion()
        #expect(detail.deletionOutcome == nil)
        #expect(repository.deleteCallCount == 1)
    }

    // Relecture m4 : l'alerte fermée, la fiche ne propose plus de supprimer l'aliment, et un second appel n'envoie rien.
    @Test func deletedFoodCannotBeDeletedTwice() async throws {
        let repository = FakeFoodRepository()
        let created = try #require(await {
            let form = makeForm(repository)
            fill(form, "220", "18", "25", "5")
            return await form.save()
        }())
        let detail = FoodDetailViewModel(
            foodID: created.id, name: created.name, ciqualCode: nil, repository: repository, session: MealScreenSupport.session()
        )
        await detail.load()
        #expect(detail.canDelete)
        await detail.deleteFood()
        #expect(!detail.canDelete)

        detail.acknowledgeDeletion()
        #expect(detail.completedDeletion == .deleted)
        #expect(!detail.canDelete)
        await detail.deleteFood()
        #expect(repository.deleteCallCount == 1)
        #expect(detail.deletionError == nil)
    }

    // Requêtes réelles : corps du POST (sans labelsVerified, unité en `portions`), outcome du DELETE décodé.
    @Test func apiRequests() async throws {
        let api = StubAPI { request in
            if request.httpMethod == "DELETE" {
                return (200, Data(#"{"id":"\#(MealFixtures.eggFoodID)","outcome":"archived"}"#.utf8))
            }
            return (201, Data(MealFixtures.foodDetailJSON.utf8))
        }
        let repository = APIFoodRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
        var draft = CustomFoodDraft(nameFr: " Pancakes ", kcal: 220, protein: 18, carbs: 25, fat: 5, fiber: nil, alcohol: nil)
        draft.containsAnimalProduct = true
        draft.portion = CustomFoodPortion(label: "1 pancake", grams: 40)
        _ = try await repository.createFood(draft)

        let post = try #require(api.requests.first)
        #expect(post.httpMethod == "POST")
        #expect(post.url?.path == "/appios/foods")
        let body = try post.jsonBody()
        #expect(body["nameFr"] as? String == "Pancakes")
        #expect(body["kcal100g"] as? Int == 220)
        #expect(body["containsAnimalProduct"] as? Bool == true)
        #expect(body["labelsVerified"] == nil)
        #expect(body["fiber100g"] == nil)
        let portions = try #require(body["portions"] as? [[String: Any]])
        #expect(portions.first?["labelFr"] as? String == "1 pancake")
        #expect(portions.first?["grams"] as? Int == 40)

        let id = try #require(UUID(uuidString: MealFixtures.eggFoodID))
        #expect(try await repository.deleteFood(id: id) == .archived)
        #expect(api.requests.last?.url?.path == "/appios/foods/\(MealFixtures.eggFoodID.lowercased())")
    }
}
