import Foundation
import Testing
@testable import ZakFit

// Photo d'un plat (UC16, US17, RG28) : proposition sans présélection, grammes estimés gardés, origine `photo`.
// L'analyse elle-même tourne sur le modèle d'Apple (iOS 27) : elle n'est pas appelée ici. La proposition part
// d'une réponse type, et la recherche des aliments passe par l'API simulée.
@MainActor
struct MealPhotoTests {
    private let analysis = MealPhotoAnalysis(
        dish: "Poulet grillé, riz et brocolis",
        items: [
            .init(name: "poulet", estimatedG: 150),
            .init(name: "  ", estimatedG: 40),
            .init(name: "riz", estimatedG: 9000),
        ]
    )

    private func makeProposal(_ api: StubAPI) -> MealPhotoViewModel {
        MealPhotoViewModel(foodService: FoodService(apiClient: api.client(), sessionStore: api.session()), session: api.session())
    }

    // Sur le simulateur iOS 26 des tests, la photo n'est jamais proposée : le bouton n'apparaît pas.
    @Test func photoIsUnavailableBeforeIOS27() {
        if #unavailable(iOS 27.0) {
            #expect(!MealPhotoAnalyzer().isAvailable)
        }
    }

    // Décision du 09/12 : une ligne par aliment vu, les résultats de la recherche dessous, et rien de choisi d'avance.
    @Test func proposalPreselectsNothing() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.foodPageJSON)
        let proposal = makeProposal(api)
        await proposal.show(analysis)

        #expect(proposal.phase == .proposal)
        #expect(proposal.dish == "Poulet grillé, riz et brocolis")
        #expect(proposal.lines.map(\.seenName) == ["poulet", "riz"], "Un nom vide est écarté.")
        #expect(proposal.lines.allSatisfy { $0.chosenFoodID == nil })
        #expect(proposal.lines.allSatisfy { if case .loaded(let foods) = $0.candidates { !foods.isEmpty } else { false } })
        #expect(!proposal.canConfirm)
        // Le nom vu est cherché en français, quelle que soit la langue de l'app.
        let query = try #require(api.requests.first?.url?.query())
        #expect(query.contains("search=poulet"))
        #expect(query.contains("lang=fr"))
    }

    // Les grammes estimés sont bornés à 5 000 g comme l'API, et gardés avec la ligne choisie.
    @Test func chosenLineKeepsTheEstimatedGrams() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.foodPageJSON)
        let proposal = makeProposal(api)
        await proposal.show(analysis)
        let rice = try #require(proposal.lines.last)
        #expect(rice.estimatedG == 5000)

        for index in proposal.lines.indices {
            guard case .loaded(let foods) = proposal.lines[index].candidates else { continue }
            proposal.lines[index].chosenFoodID = foods.first?.id
        }
        #expect(proposal.canConfirm)
        #expect(proposal.choices.map(\.estimatedG) == [150, 5000])
    }

    // Rien de vu sur la photo : l'écran le dit, sans recherche.
    @Test func analysisWithoutFoodFails() async {
        let api = StubAPI(status: 200, json: MealFixtures.foodPageJSON)
        let proposal = makeProposal(api)
        await proposal.show(MealPhotoAnalysis(dish: "", items: []))
        #expect(proposal.phase == .failed)
        #expect(api.requests.isEmpty)
    }

    // Les lignes choisies rejoignent le brouillon avec leur estimation : le repas part avec `origin = photo`.
    @Test func photoLinesMakeAPhotoMeal() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.foodPageJSON)
        let proposal = makeProposal(api)
        await proposal.show(MealPhotoAnalysis(dish: "Poulet", items: [.init(name: "poulet", estimatedG: 150)]))
        guard case .loaded(let foods) = try #require(proposal.lines.first).candidates else {
            Issue.record("Résultats attendus sous la ligne")
            return
        }
        proposal.lines[0].chosenFoodID = foods.first?.id

        let editor = MealEditorViewModel(
            mealType: .lunch,
            eatenOn: LocalDate("2026-12-07")!,
            mealService: MealService(apiClient: .preview),
            foodService: FoodService(apiClient: .preview),
            session: .preview()
        )
        #expect(editor.origin == .manual)
        #expect(editor.addPhotoLines(proposal.choices) == 1)
        #expect(editor.origin == .photo)
        #expect(editor.lines.first?.input.estimatedG == 150)
    }
}

// Encodage des corps : `estimatedG` part dans le POST d'un repas photo, jamais dans un autre POST ni dans le PUT.
@MainActor
struct MealPhotoEncodingTests {
    private let day = LocalDate("2026-12-07")!

    private func service(_ api: StubAPI) -> MealService {
        MealService(apiClient: api.client(keychain: StubAPI.keychain(token: "jwt")), sessionStore: api.session())
    }

    @Test func photoMealSendsEstimatedGramsOnCreation() async throws {
        let api = StubAPI(status: 201, json: MealFixtures.mealJSON)
        let oatID = try #require(UUID(uuidString: MealFixtures.oatFoodID))
        let eggID = try #require(UUID(uuidString: MealFixtures.eggFoodID))
        let draft = MealDraft(mealType: .lunch, eatenOn: day, lines: [
            MealLineInput(foodID: oatID, quantity: .grams(60), estimatedG: Decimal(string: "55.5")),
            MealLineInput(foodID: eggID, quantity: .grams(100)),
        ])
        _ = try await service(api).createMeal(draft, origin: .photo)

        let body = try #require(api.requests.first).jsonBody()
        #expect(body["origin"] as? String == "photo")
        let items = try #require(body["items"] as? [[String: Any]])
        #expect(Set(items[0].keys) == ["foodID", "quantityG", "estimatedG"])
        #expect((items[0]["estimatedG"] as? NSNumber)?.decimalValue == Decimal(string: "55.5"))
        #expect(Set(items[1].keys) == ["foodID", "quantityG"])
    }

    @Test func otherOriginsNeverSendEstimatedGrams() async throws {
        let api = StubAPI(status: 201, json: MealFixtures.mealJSON)
        let oatID = try #require(UUID(uuidString: MealFixtures.oatFoodID))
        let draft = MealDraft(mealType: .lunch, eatenOn: day, lines: [
            MealLineInput(foodID: oatID, quantity: .grams(60), estimatedG: 55),
        ])
        _ = try await service(api).createMeal(draft, origin: .manual)
        let body = try #require(api.requests.first).jsonBody()
        let items = try #require(body["items"] as? [[String: Any]])
        #expect(items[0]["estimatedG"] == nil)
    }

    @Test func updateNeverSendsEstimatedGrams() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.mealJSON)
        let mealID = try #require(UUID(uuidString: MealFixtures.mealID))
        let oatID = try #require(UUID(uuidString: MealFixtures.oatFoodID))
        let lineID = try #require(UUID(uuidString: MealFixtures.oatLineID))
        let draft = MealDraft(mealType: .lunch, eatenOn: day, lines: [
            MealLineInput(id: lineID, foodID: oatID, quantity: .grams(60), estimatedG: 55),
            MealLineInput(foodID: oatID, quantity: .grams(20), estimatedG: 25),
        ])
        _ = try await service(api).updateMeal(id: mealID, with: draft)
        let body = try #require(api.requests.first).jsonBody()
        #expect(body["origin"] == nil)
        let items = try #require(body["items"] as? [[String: Any]])
        #expect(items.allSatisfy { $0["estimatedG"] == nil })
    }
}
