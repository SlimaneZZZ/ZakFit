import Foundation
import Testing
@testable import ZakFit

struct FoodRepositoryTests {
    private func repository(_ api: StubAPI, tokenStore: InMemoryTokenStore = InMemoryTokenStore(token: "jwt")) -> APIFoodRepository {
        APIFoodRepository(client: api.client(tokenStore: tokenStore))
    }

    @Test func searchSendsExactURL() async throws {
        let api = StubAPI(status: 200, json: #"{"items":[],"metadata":{"page":1,"per":20,"total":0}}"#)
        _ = try await repository(api).searchFoods(FoodSearchQuery(text: "pain"))

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "http://\(api.host)/appios/foods?search=pain&includeIncompatible=false&page=1&per=20")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt")
    }

    // « + », « & » et les accents restent du texte cherché ; les filtres facultatifs ne partent que s'ils servent.
    @Test func searchEncodesTextAndOptionalFilters() async throws {
        let api = StubAPI(status: 200, json: #"{"items":[],"metadata":{"page":2,"per":1,"total":0}}"#)
        let groupID = try #require(UUID(uuidString: "9a39fb58-750f-59af-99e1-b84de0262213"))
        let query = FoodSearchQuery(
            text: "pâte + œuf&co", includeIncompatible: true, onlyCustom: true, foodGroupID: groupID, language: .en, page: 2, per: 1
        )
        _ = try await repository(api).searchFoods(query)

        let url = try #require(api.requests.first?.url)
        #expect(url.query(percentEncoded: true) == "search=p%C3%A2te%20%2B%20%C5%93uf%26co&includeIncompatible=true&onlyCustom=true"
            + "&foodGroupID=9a39fb58-750f-59af-99e1-b84de0262213&lang=en&page=2&per=1")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "search" }?.value == "pâte + œuf&co")
    }

    @Test func searchDecodesPageWithCompatibility() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.foodPageJSON)
        let page = try await repository(api).searchFoods(FoodSearchQuery(text: "pa", includeIncompatible: true, per: 2))

        #expect(page.items.count == 2)
        #expect(page.total == 3)
        #expect(page.hasMore)
        let peanut = page.items[0]
        #expect(peanut.ciqualCode == "15202")
        #expect(peanut.name == LocalizedName(fr: "Beurre de cacahuète ou pâte d'arachide", en: "Peanut butter or peanut paste"))
        #expect(peanut.per100g.kcal == 643)
        #expect(peanut.compatibility == Compatibility(
            status: .incompatible, conflicts: [CompatibilityConflict(kind: .allergen, code: "arachides")], notices: []
        ))
        let custom = page.items[1]
        #expect(custom.ciqualCode == nil)
        #expect(custom.isCustom)
        #expect(custom.name.text(languageCode: "en") == "Pancakes protéinés maison")
        #expect(custom.compatibility.status == .unverified)
        #expect(custom.compatibility.notices == [.labelsNotVerified])
    }

    // Les nombres JSON de Vapor se décodent en Decimal sans passer par un Double approché.
    @Test func decimalsAreDecodedExactly() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.foodPageJSON)
        let custom = try await repository(api).searchFoods(FoodSearchQuery(text: "pa")).items[1]

        #expect(custom.per100g.proteinG == Decimal(string: "28.9"))
        #expect(custom.per100g.fatG == Decimal(string: "0.023"))
        #expect(custom.per100g.proteinG.description == "28.9")
    }

    @Test func detailDecodesPortionsAllergensAndGroup() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.foodDetailJSON)
        let id = try #require(UUID(uuidString: MealFixtures.eggFoodID))
        let food = try await repository(api).food(id: id)

        #expect(api.requests.first?.url?.path() == "/appios/foods/\(MealFixtures.eggFoodID)")
        #expect(food.id == id)
        #expect(food.ciqualCode == "22000")
        #expect(food.per100g.fatG == Decimal(string: "9.83"))
        #expect(food.fiber100g == 0)
        #expect(food.alcohol100g == nil)
        #expect(food.containsAnimalProduct)
        #expect(food.foodGroup?.ciqualGroupCode == "04")
        #expect(food.allergens.map(\.code) == ["oeufs"])
        #expect(food.portions.first?.grams == 50)
        #expect(food.portions.first?.label.text(languageCode: "en") == "1 medium egg (US large)")
        #expect(food.compatibility.status == .compatible)
    }

    @Test func detailWithoutCiqualCodeKeyDecodes() async throws {
        let json = MealFixtures.foodDetailJSON.replacingOccurrences(of: #""ciqualCode":"22000","#, with: "")
        let api = StubAPI(status: 200, json: json)
        let food = try await repository(api).food(id: UUID())
        #expect(food.ciqualCode == nil)
    }

    @Test func allergensAreDecoded() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.allergensJSON)
        let allergens = try await repository(api).allergens()
        #expect(api.requests.first?.url?.path() == "/appios/allergens")
        #expect(allergens.map(\.code) == ["gluten", "arachides"])
        #expect(allergens[1].name.text(languageCode: "fr") == "Arachides")
    }

    // Amendement I1 : un 403 sur /appios/foods est un refus métier ; la session continue.
    @Test(arguments: [false, true])
    func businessForbiddenOnFoodsKeepsToken(detail: Bool) async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Un aliment de base ne se modifie que dans le back-office."))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        let repository = repository(api, tokenStore: tokenStore)
        await #expect(throws: AppError.actionDenied) {
            if detail {
                _ = try await repository.food(id: UUID())
            } else {
                _ = try await repository.searchFoods(FoodSearchQuery(text: "pain"))
            }
        }
        #expect(try tokenStore.readToken() == "jwt")
    }

    // AccountStatusMiddleware passe avant la route : un compte suspendu perd sa session, même sur /appios/foods.
    @Test func suspendedAccountOnFoodsEndsSession() async throws {
        let reason = "Ton compte est suspendu."
        let api = StubAPI(status: 403, json: Fixtures.errorJSON(reason, code: "account_suspended"))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        await #expect(throws: AppError.forbidden(reason: reason)) {
            _ = try await repository(api, tokenStore: tokenStore).searchFoods(FoodSearchQuery(text: "pain"))
        }
        #expect(try tokenStore.readToken() == nil)
    }

    // Fiabilité, 403 lisible : sans code, le texte « Ton compte est… » ne met plus fin à la session.
    @Test func suspendedTextWithoutCodeOnFoodsIsABusinessRefusal() async throws {
        let api = StubAPI(status: 403, json: Fixtures.errorJSON("Ton compte est suspendu."))
        let tokenStore = InMemoryTokenStore(token: "jwt")
        await #expect(throws: AppError.actionDenied) {
            _ = try await repository(api, tokenStore: tokenStore).food(id: UUID())
        }
        #expect(try tokenStore.readToken() == "jwt")
    }
}
