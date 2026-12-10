import Foundation
import Testing
@testable import ZakFit

@MainActor
struct MealServiceTests {
    private let day = LocalDate("2026-12-07")!

    private func service(_ api: StubAPI, keychain: KeychainService = StubAPI.keychain(token: "jwt")) -> MealService {
        MealService(apiClient: api.client(keychain: keychain), sessionStore: api.session())
    }

    private func resolve(_ resource: LocalizedStringResource, in language: String) -> String {
        var resource = resource
        resource.locale = Locale(identifier: language)
        return String(localized: resource)
    }

    @Test func mealsOfDayAreReadWithDateParameter() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.mealDaysJSON)
        let meals = try await service(api).meals(on: day)

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "http://\(api.host)/appios/meals?date=2026-12-07")
        let meal = try #require(meals.first)
        #expect(meals.count == 1)
        #expect(meal.mealType == .breakfast)
        #expect(meal.eatenOn == day)
        #expect(meal.totals.kcal == Decimal(string: "361.4"))
        #expect(meal.totals.fatG == Decimal(string: "14.52"))

        let oats = meal.lines[0]
        #expect(oats.ciqualCode == nil)
        #expect(oats.quantity == .grams(60))
        #expect(oats.values.fatG == Decimal(string: "4.69"))

        let eggs = meal.lines[1]
        let portionID = try #require(UUID(uuidString: MealFixtures.eggPortionID))
        #expect(eggs.ciqualCode == "22000")
        #expect(eggs.quantityG == 100)
        #expect(eggs.quantity == .units(portionID: portionID, count: 2))
        #expect(eggs.portion?.label.text(languageCode: "fr") == "1 œuf moyen (calibre US « large »)")
    }

    @Test func emptyDayGivesNoMeal() async throws {
        let json = #"{"from":"2026-12-07","to":"2026-12-07","days":[],"totals":{"kcal":0,"proteinG":0,"carbsG":0,"fatG":0}}"#
        // Le faux serveur doit vivre jusqu'à la réponse : il se retire à sa libération.
        let api = StubAPI(status: 200, json: json)
        let meals = try await service(api).meals(on: day)
        #expect(meals.isEmpty)
    }

    // POST : type, jour, origine et lignes, soit en grammes, soit en unités. Aucune valeur nutritionnelle (RG24).
    @Test func createSendsDraftWithoutNutritionValues() async throws {
        let api = StubAPI(status: 201, json: MealFixtures.mealJSON)
        let oatID = try #require(UUID(uuidString: MealFixtures.oatFoodID))
        let eggID = try #require(UUID(uuidString: MealFixtures.eggFoodID))
        let portionID = try #require(UUID(uuidString: MealFixtures.eggPortionID))
        let draft = MealDraft(mealType: .breakfast, eatenOn: day, lines: [
            MealLineInput(foodID: oatID, quantity: .grams(Decimal(string: "60.5")!)),
            MealLineInput(foodID: eggID, quantity: .units(portionID: portionID, count: 2)),
        ])
        let meal = try await service(api).createMeal(draft, origin: .manual)

        #expect(meal.id == UUID(uuidString: MealFixtures.mealID))
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "http://\(api.host)/appios/meals")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try request.jsonBody()
        #expect(body["mealType"] as? String == "breakfast")
        #expect(body["eatenOn"] as? String == "2026-12-07")
        #expect(body["origin"] as? String == "manual")
        let items = try #require(body["items"] as? [[String: Any]])
        #expect(items.count == 2)
        #expect(Set(items[0].keys) == ["foodID", "quantityG"])
        #expect((items[0]["foodID"] as? String)?.lowercased() == MealFixtures.oatFoodID)
        #expect((items[0]["quantityG"] as? NSNumber)?.decimalValue == Decimal(string: "60.5"))
        #expect(Set(items[1].keys) == ["foodID", "foodPortionID", "portionCount"])
        #expect((items[1]["foodPortionID"] as? String)?.lowercased() == MealFixtures.eggPortionID)
        #expect(items[1]["portionCount"] as? Int == 2)
    }

    // PUT : la liste complète ; les lignes gardées renvoient leur id et leur saisie, la ligne ajoutée n'a pas d'id (RG25).
    @Test func updateSendsCompleteListWithKeptIDs() async throws {
        let readAPI = StubAPI(status: 200, json: MealFixtures.mealDaysJSON)
        let meal = try await service(readAPI).meals(on: day)[0]
        let api = StubAPI(status: 200, json: MealFixtures.mealJSON)
        let addedFood = UUID()
        var draft = meal.draft
        draft.mealType = .snack
        draft.lines.append(MealLineInput(foodID: addedFood, quantity: .grams(150)))
        _ = try await service(api).updateMeal(id: meal.id, with: draft)

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path() == "/appios/meals/\(MealFixtures.mealID)")
        let body = try request.jsonBody()
        #expect(body["mealType"] as? String == "snack")
        #expect(body["eatenOn"] as? String == "2026-12-07")
        #expect(body["origin"] == nil)
        let items = try #require(body["items"] as? [[String: Any]])
        #expect(items.count == 3)
        #expect((items[0]["id"] as? String)?.lowercased() == MealFixtures.oatLineID)
        #expect(items[0]["quantityG"] as? Int == 60)
        #expect((items[1]["id"] as? String)?.lowercased() == MealFixtures.eggLineID)
        #expect((items[1]["foodPortionID"] as? String)?.lowercased() == MealFixtures.eggPortionID)
        #expect(items[1]["portionCount"] as? Int == 2)
        #expect(items[1]["quantityG"] == nil)
        #expect(items[2]["id"] == nil)
        #expect((items[2]["foodID"] as? String)?.lowercased() == addedFood.uuidString.lowercased())
    }

    @Test func deleteAcceptsNoContent() async throws {
        let api = StubAPI { _ in (204, Data()) }
        let id = try #require(UUID(uuidString: MealFixtures.mealID))
        try await service(api).deleteMeal(id: id)

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path() == "/appios/meals/\(MealFixtures.mealID)")
    }

    @Test func mealIsReadByID() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.mealJSON)
        let id = try #require(UUID(uuidString: MealFixtures.mealID))
        let meal = try await service(api).meal(id: id)
        #expect(meal.lines.count == 2)
        #expect(api.requests.first?.url?.path() == "/appios/meals/\(MealFixtures.mealID)")
    }

    // 409 d'un aliment archivé (RG22) : message du catalogue, jamais le texte de l'API, et la session continue.
    @Test(arguments: [false, true])
    func archivedFoodConflictIsTranslated(update: Bool) async throws {
        let api = StubAPI(status: 409, json: Fixtures.errorJSON("L'aliment « Oeuf cru » est archivé : il ne s'ajoute plus à un repas ni à un favori."))
        let keychain = StubAPI.keychain(token: "jwt")
        let service = service(api, keychain: keychain)
        let draft = MealDraft(mealType: .lunch, eatenOn: day, lines: [MealLineInput(foodID: UUID(), quantity: .grams(100))])
        await #expect(throws: AppError.conflict(reason: .archivedFood)) {
            if update {
                _ = try await service.updateMeal(id: UUID(), with: draft)
            } else {
                _ = try await service.createMeal(draft, origin: .manual)
            }
        }
        #expect(try keychain.readToken() == "jwt")

        let message = AppError.conflict(reason: .archivedFood).message
        #expect(resolve(message, in: "fr") == "Un aliment de ce repas a été archivé : il ne s'ajoute plus. Retire-le pour enregistrer.")
        #expect(resolve(message, in: "en") == "A food in this meal has been archived and can't be added anymore. Remove it to save.")
    }

    @Test func dayReadsMealsConsumedAndTarget() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.historyDayJSON(target: MealFixtures.calorieTargetJSON))
        let mealDay = try await MealService(apiClient: api.client(keychain: StubAPI.keychain(token: "jwt")), sessionStore: api.session()).day(day)

        #expect(api.requests.first?.url?.absoluteString == "http://\(api.host)/appios/history/days/2026-12-07")
        #expect(mealDay.date == day)
        #expect(mealDay.meals.count == 1)
        #expect(mealDay.consumed.kcal == Decimal(string: "361.4"))
        #expect(mealDay.calorieTarget == DayCalorieTarget(
            kcal: 2440, proteinG: 92, carbsG: 293, fatG: 100, mode: .computed, effectiveFrom: LocalDate("2026-11-07")!
        ))
    }

    @Test func dayWithoutGoalHasNoTarget() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.historyDayJSON(target: nil))
        let mealDay = try await MealService(apiClient: api.client(keychain: StubAPI.keychain(token: "jwt")), sessionStore: api.session()).day(day)
        #expect(mealDay.calorieTarget == nil)
    }

    @Test(arguments: MealType.allCases)
    func mealTypeTitleExistsInFrenchAndEnglish(type: MealType) {
        let french = resolve(type.title, in: "fr")
        let english = resolve(type.title, in: "en")
        #expect(!french.isEmpty && !english.isEmpty)
        #expect(french != english)
    }
}
