import Foundation
import Testing
@testable import ZakFit

// Favoris (lot 4) : partir d'un favori (brouillon `origin = favorite`, lignes archivées retirées), enregistrer un repas
// comme favori (nom prérempli, 409 qui garde la saisie), renommer et supprimer.
@MainActor
struct FavoriteMealsTests {
    private let instant = MealScreenSupport.instant("2026-12-08T11:00:00Z")
    private var clock: FixedClock { FixedClock(instant: instant) }
    private let today = LocalDate("2026-12-08")!

    private func favoritesViewModel(
        _ repository: FakeFavoriteMealRepository,
        meals: FakeMealRepository,
        onMealSaved: @escaping @MainActor (Meal) async -> Void = { _ in }
    ) -> FavoriteMealsViewModel {
        FavoriteMealsViewModel(
            repository: repository,
            mealRepository: meals,
            foodRepository: FakeFoodRepository(),
            clock: clock,
            session: MealScreenSupport.session(),
            mealType: .breakfast,
            eatenOn: today,
            onMealSaved: onMealSaved
        )
    }

    @Test func listIsSortedByNameWithTotals() async throws {
        let viewModel = favoritesViewModel(FakeFavoriteMealRepository(), meals: FakeMealRepository(clock: clock, meals: []))
        await viewModel.load()

        #expect(viewModel.favorites.map(\.name) == ["Bowl poulet riz", "Petit-déj avoine"])
        let breakfast = try #require(viewModel.favorites.last)
        #expect(breakfast.lines.count == 3)
        #expect(FoodTestData.same(breakfast.totals.kcal, breakfast.lines.map(\.currentValues).total.kcal))
    }

    @Test func emptyListIsLoaded() async {
        let viewModel = favoritesViewModel(FakeFavoriteMealRepository(favorites: []), meals: FakeMealRepository(clock: clock, meals: []))
        await viewModel.load()

        #expect(viewModel.state == .loaded([]))
    }

    // Oracle : un favori prérempli puis enregistré donne un repas `origin = favorite` ; la ligne d'un aliment archivé
    // est retirée avant l'envoi et signalée, les autres gardent leurs quantités et leurs valeurs actuelles.
    @Test func favoriteGivesAFavoriteDraftWithoutArchivedLines() async throws {
        let favorites = FakeFavoriteMealRepository()
        favorites.archive(foodID: FakeFoodCatalog.banana.id)
        let meals = FakeMealRepository(clock: clock, meals: [])
        var saved: Meal?
        let viewModel = favoritesViewModel(favorites, meals: meals, onMealSaved: { saved = $0 })
        await viewModel.load()
        let breakfast = try #require(viewModel.favorites.first { $0.name == "Petit-déj avoine" })
        #expect(breakfast.lines.contains { $0.foodIsArchived })

        let editor = try #require(await viewModel.openEditor(for: breakfast))
        #expect(editor.origin == .favorite)
        #expect(editor.mode == .create)
        #expect(editor.mealType == .breakfast)
        #expect(editor.eatenOn == today)
        #expect(editor.removedArchivedFoods == [FakeFoodCatalog.banana.name])
        let expectedFoods: Set<UUID> = [FakeFoodCatalog.oatFlakes.id, FakeFoodCatalog.semiSkimmedMilk.id]
        #expect(Set(editor.lines.map(\.foodID)) == expectedFoods)
        #expect(editor.lines.count == 2)
        // Lignes nouvelles : aucune ne porte d'id de ligne de favori.
        #expect(editor.draft.lines.allSatisfy { $0.id == nil })
        #expect(editor.draft.lines.contains { $0.foodID == FakeFoodCatalog.oatFlakes.id && $0.quantity == .grams(50) })
        let kept = breakfast.lines.filter { !$0.foodIsArchived }
        #expect(FoodTestData.same(editor.totals.kcal, kept.map(\.currentValues).total.kcal))
        // Le favori prérempli n'est pas une saisie : le fermer ne demande rien.
        #expect(!editor.hasChanges)

        #expect(await editor.save())
        let meal = try #require(saved)
        #expect(meal.origin == .favorite)
        #expect(meal.lines.count == 2)
        #expect(meals.createCallCount == 1)
    }

    @Test func openingAMissingFavoriteShowsTheError() async throws {
        let favorites = FakeFavoriteMealRepository()
        let viewModel = favoritesViewModel(favorites, meals: FakeMealRepository(clock: clock, meals: []))
        await viewModel.load()
        let first = try #require(viewModel.favorites.first)
        favorites.setFailure(.network)

        #expect(await viewModel.openEditor(for: first) == nil)
        #expect(viewModel.actionError == .network)
        #expect(viewModel.busyFavoriteID == nil)
    }

    // « Enregistrer comme favori » : nom prérempli « <Type> du <JJ/MM> », lignes du repas sans id.
    @Test func saveAsFavoritePrefillsTheNameAndSendsTheLines() async throws {
        let egg = FakeFoodCatalog.rawEgg
        let line = FoodTestData.savedLine(egg, quantity: .units(portionID: egg.portions[0].id, count: 2))
        let meal = FoodTestData.meal(.lunch, on: today, lines: [line], at: instant)
        let repository = FakeFavoriteMealRepository(favorites: [])

        let editor = FavoriteNameEditor(meal: meal, repository: repository, session: MealScreenSupport.session(), locale: Locale(identifier: "fr_FR"))
        #expect(editor.name.hasPrefix(String(localized: MealType.lunch.title)))
        #expect(editor.name.hasSuffix("08/12"))
        #expect(editor.canSave)

        let favorite = try #require(await editor.save())
        #expect(favorite.name == editor.name)
        #expect(repository.createdLines == [[MealLineInput(id: nil, foodID: egg.id, quantity: .units(portionID: egg.portions[0].id, count: 2))]])
        #expect(editor.errorMessage == nil)
    }

    // Oracle : nom déjà pris (sans casse ni accents) → message de l'API traduit, saisie gardée, rien d'enregistré.
    @Test func takenNameKeepsTheInput() async throws {
        let repository = FakeFavoriteMealRepository()
        let line = FoodTestData.savedLine(FakeFoodCatalog.banana, quantity: .grams(120))
        let meal = FoodTestData.meal(.breakfast, on: today, lines: [line], at: instant)
        let editor = FavoriteNameEditor(meal: meal, repository: repository, session: MealScreenSupport.session())
        editor.name = "  petit-dej AVOINE "

        #expect(await editor.save() == nil)
        #expect(editor.name == "  petit-dej AVOINE ")
        let message = try #require(editor.errorMessage)
        #expect(String(localized: message) == String(localized: ConflictReason.favoriteNameTaken.message))
        #expect(try await repository.favorites().count == 2)

        // Nouvel essai avec un autre nom : le message disparaît.
        editor.name = "Petit-déj avoine bis"
        #expect(await editor.save() != nil)
        #expect(editor.errorMessage == nil)
    }

    @Test(arguments: ["", "   ", String(repeating: "é", count: 81)])
    func invalidNameIsRefusedBeforeSending(name: String) async {
        let repository = FakeFavoriteMealRepository(favorites: [])
        let line = FoodTestData.savedLine(FakeFoodCatalog.banana, quantity: .grams(120))
        let editor = FavoriteNameEditor(
            meal: FoodTestData.meal(.snack, on: today, lines: [line], at: instant),
            repository: repository,
            session: MealScreenSupport.session()
        )
        editor.name = name

        #expect(!editor.canSave)
        #expect(await editor.save() == nil)
        #expect(editor.errorMessage != nil)
        #expect(repository.createCallCount == 0)
    }

    @Test func eightyCharactersAreAccepted() async {
        let repository = FakeFavoriteMealRepository(favorites: [])
        let line = FoodTestData.savedLine(FakeFoodCatalog.banana, quantity: .grams(120))
        let editor = FavoriteNameEditor(
            meal: FoodTestData.meal(.snack, on: today, lines: [line], at: instant),
            repository: repository,
            session: MealScreenSupport.session()
        )
        editor.name = String(repeating: "é", count: 80)

        #expect(editor.canSave)
        #expect(await editor.save() != nil)
    }

    // Une ligne d'aliment archivé ne part pas (l'API répondrait 409) ; un repas tout archivé ne peut pas devenir un favori.
    @Test func archivedLinesAreLeftOut() async throws {
        let archivedRice = FoodTestData.copy(FakeFoodCatalog.cookedWhiteRice, archived: true)
        let rice = FoodTestData.savedLine(archivedRice, quantity: .grams(150))
        let banana = FoodTestData.savedLine(FakeFoodCatalog.banana, quantity: .grams(120))
        let repository = FakeFavoriteMealRepository(favorites: [])

        let editor = FavoriteNameEditor(
            meal: FoodTestData.meal(.lunch, on: today, lines: [rice, banana], at: instant),
            repository: repository,
            session: MealScreenSupport.session()
        )
        #expect(await editor.save() != nil)
        #expect(repository.createdLines.last?.map(\.foodID) == [FakeFoodCatalog.banana.id])

        let allArchived = FavoriteNameEditor(
            meal: FoodTestData.meal(.dinner, on: today, lines: [rice], at: instant),
            repository: repository,
            session: MealScreenSupport.session()
        )
        #expect(!allArchived.hasLines)
        #expect(!allArchived.canSave)
        #expect(allArchived.errorMessage != nil)
        #expect(await allArchived.save() == nil)
        #expect(repository.createCallCount == 1)
    }

    @Test func renameKeepsTheInputOnConflictThenRenames() async throws {
        let repository = FakeFavoriteMealRepository()
        let viewModel = favoritesViewModel(repository, meals: FakeMealRepository(clock: clock, meals: []))
        await viewModel.load()
        let bowl = try #require(viewModel.favorites.first)

        let editor = viewModel.makeRenameEditor(for: bowl)
        #expect(editor.name == "Bowl poulet riz")
        editor.name = "PETIT-DÉJ AVOINE"
        #expect(await editor.save() == nil)
        #expect(editor.name == "PETIT-DÉJ AVOINE")
        #expect(editor.errorMessage != nil)

        editor.name = "Bowl du midi"
        #expect(await editor.save()?.name == "Bowl du midi")
        await viewModel.load()
        #expect(viewModel.favorites.map(\.name) == ["Bowl du midi", "Petit-déj avoine"])
    }

    @Test func deleteRemovesTheFavoriteAndReloads() async throws {
        let repository = FakeFavoriteMealRepository()
        let viewModel = favoritesViewModel(repository, meals: FakeMealRepository(clock: clock, meals: []))
        await viewModel.load()
        let bowl = try #require(viewModel.favorites.first)

        #expect(await viewModel.delete(bowl))
        #expect(repository.deleteCallCount == 1)
        #expect(viewModel.favorites.map(\.name) == ["Petit-déj avoine"])

        repository.setFailure(.server)
        let other = try #require(viewModel.favorites.first)
        #expect(!(await viewModel.delete(other)))
        #expect(viewModel.actionError == .server)
        #expect(viewModel.favorites.count == 1)
    }

    // Requêtes réelles : POST sans id de ligne, 409 traduit en « nom déjà pris », PATCH avec le seul nom, DELETE 204.
    @Test func apiRequestsAndConflict() async throws {
        let api = StubAPI { request in
            switch (request.httpMethod, request.url?.path) {
            case ("POST", "/appios/favorite-meals"):
                return (409, Data(Fixtures.errorJSON("Tu as déjà un favori de ce nom.").utf8))
            case ("DELETE", _):
                return (204, Data())
            default:
                return (200, Data(#"{"id":"0a1b2c3d-0000-4000-8000-000000000001","name":"Bowl","createdAt":"2026-12-08T10:00:00Z","items":[{"id":"0a1b2c3d-0000-4000-8000-000000000002","foodID":"f00d0000-0000-4000-8000-000000013005","ciqualCode":"13005","foodNameFr":"Banane","foodNameEn":null,"foodIsArchived":true,"quantityG":120,"foodPortionID":null,"portionLabelFr":null,"portionLabelEn":null,"portionCount":null,"currentValues":{"kcal":103.37,"proteinG":1.1,"carbsG":23.6,"fatG":0.3}}],"totals":{"kcal":103.37,"proteinG":1.1,"carbsG":23.6,"fatG":0.3}}"#.utf8))
            }
        }
        let repository = APIFavoriteMealRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
        let id = try #require(UUID(uuidString: "0A1B2C3D-0000-4000-8000-000000000001"))

        await #expect(throws: AppError.conflict(reason: .favoriteNameTaken)) {
            try await repository.createFavorite(name: " Bowl ", lines: [
                MealLineInput(id: UUID(), foodID: FakeFoodCatalog.banana.id, quantity: .grams(120)),
            ])
        }
        let post = try #require(api.requests.first)
        let body = try post.jsonBody()
        #expect(body["name"] as? String == "Bowl")
        let items = try #require(body["items"] as? [[String: Any]])
        #expect(items.count == 1)
        #expect(items[0]["id"] == nil)
        #expect(items[0]["quantityG"] as? Int == 120)

        let renamed = try await repository.renameFavorite(id: id, to: "Bowl")
        #expect(renamed.lines.first?.foodIsArchived == true)
        #expect(renamed.lines.first?.currentValues.kcal == Decimal(string: "103.37"))
        let patch = try #require(api.requests.last)
        #expect(patch.httpMethod == "PATCH")
        #expect(patch.url?.path == "/appios/favorite-meals/0a1b2c3d-0000-4000-8000-000000000001")
        #expect(try patch.jsonBody().keys.sorted() == ["name"])

        try await repository.deleteFavorite(id: id)
        #expect(api.requests.last?.httpMethod == "DELETE")
    }
    // MARK: - Corrections de la relecture du lot 4

    // I1 : les deux 409 d'un favori. L'API n'envoie pas de code : seul le texte exact de LinesError.archivedFood
    // donne « aliment archivé » ; tout autre 409 de ces routes garde le sens de la route (nom pris).
    @Test(arguments: [
        ("POST", "L'aliment « Biscuit four » est archivé : il ne s'ajoute plus à un repas ni à un favori.", ConflictReason.favoriteArchivedFood),
        ("PATCH", "L'aliment « Biscuit four » est archivé : il ne s'ajoute plus à un repas ni à un favori.", .favoriteArchivedFood),
        ("POST", "Tu as déjà un favori de ce nom.", .favoriteNameTaken),
        ("PATCH", "Tu as déjà un favori de ce nom.", .favoriteNameTaken),
        // Texte voisin, mais pas celui de l'API : le sens de la route.
        ("POST", "L'aliment « Biscuit four » est introuvable.", .favoriteNameTaken),
        ("POST", "", .favoriteNameTaken),
    ])
    func favoriteConflictsAreToldApart(method: String, reason: String, expected: ConflictReason) {
        let id = UUID()
        let request: APIRequest = method == "POST"
            ? .createFavoriteMeal(CreateFavoriteMealRequest(name: "Bowl", lines: []))
            : .renameFavoriteMeal(id: id, RenameFavoriteMealRequest(name: "Bowl"))
        let data = Data(Fixtures.errorJSON(reason).utf8)

        #expect(APIClient.error(forStatus: 409, data: data, request: request) == .conflict(reason: expected))
        // Sans corps lisible : le sens de la route.
        #expect(APIClient.error(forStatus: 409, data: Data(), request: request) == .conflict(reason: .favoriteNameTaken))
    }

    // La lecture ne vaut que pour les favoris : le 409 d'un repas garde son sens, quel que soit le texte.
    @Test func mealConflictKeepsItsRouteMeaning() {
        let data = Data(Fixtures.errorJSON("Tu as déjà un favori de ce nom.").utf8)
        let draft = MealDraft(mealType: .lunch, eatenOn: today, lines: [])
        #expect(APIClient.error(forStatus: 409, data: data, request: .createMeal(CreateMealRequest(draft, origin: .manual))) == .conflict(reason: .archivedFood))
    }

    // I1 (sonde P3 de la relecture, inversée) : vrai dépôt, 409 « archivé » de l'API sur un nom libre.
    // L'alerte dit quoi faire (recharger la journée), et non « nom déjà pris » ; la saisie reste.
    @Test func archivedFoodConflictFromTheAPIIsExplained() async throws {
        let api = StubAPI(status: 409, json: Fixtures.errorJSON("L'aliment « Banane » est archivé : il ne s'ajoute plus à un repas ni à un favori."))
        let repository = APIFavoriteMealRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
        let line = FoodTestData.savedLine(FakeFoodCatalog.banana, quantity: .grams(120))
        let meal = FoodTestData.meal(.lunch, on: today, lines: [line], at: instant)
        let editor = FavoriteNameEditor(meal: meal, repository: repository, session: MealScreenSupport.session())
        editor.name = "Nom jamais utilisé"

        #expect(await editor.save() == nil)
        let message = String(localized: try #require(editor.errorMessage))
        #expect(message == String(localized: ConflictReason.favoriteArchivedFood.message))
        #expect(message != String(localized: ConflictReason.favoriteNameTaken.message))
        #expect(editor.name == "Nom jamais utilisé")
    }

    // I1 avec le faux dépôt : l'aliment est archivé après l'affichage du jour (la ligne ne le sait pas encore).
    // Le faux produit les deux 409 : aliment archivé ici, nom pris dans takenNameKeepsTheInput.
    @Test func fakeRepositoryRefusesAFoodArchivedSinceTheDayWasLoaded() async throws {
        let repository = FakeFavoriteMealRepository(favorites: [])
        let line = FoodTestData.savedLine(FakeFoodCatalog.banana, quantity: .grams(120))
        let meal = FoodTestData.meal(.lunch, on: today, lines: [line], at: instant)
        let editor = FavoriteNameEditor(meal: meal, repository: repository, session: MealScreenSupport.session())
        #expect(editor.hasLines)
        repository.archive(foodID: FakeFoodCatalog.banana.id)

        #expect(await editor.save() == nil)
        #expect(editor.errorMessage.map { String(localized: $0) } == String(localized: ConflictReason.favoriteArchivedFood.message))
        #expect(try await repository.favorites().isEmpty)
    }

    // M1 : la feuille se ferme pendant la lecture du favori (tâche annulée). La réponse arrive ensuite :
    // aucun éditeur n'est rendu, la ligne n'est plus occupée.
    @Test func closingTheSheetDuringTheReadOpensNoEditor() async throws {
        let seed = FakeFavoriteMealRepository()
        let favorite = try #require(try await seed.favorites().first)
        let repository = GatedFavoriteMealRepository(favorites: [favorite])
        let viewModel = FavoriteMealsViewModel(
            repository: repository,
            mealRepository: FakeMealRepository(clock: clock, meals: []),
            foodRepository: FakeFoodRepository(),
            clock: clock,
            session: MealScreenSupport.session(),
            mealType: .lunch,
            eatenOn: today
        )
        await viewModel.load()

        let choosing = Task { await viewModel.openEditor(for: favorite) }
        await letTaskStart()
        #expect(viewModel.busyFavoriteID == favorite.id)
        choosing.cancel()
        repository.respond(.success(favorite))

        #expect(await choosing.value == nil)
        #expect(viewModel.busyFavoriteID == nil)

        // Sans annulation, la même lecture ouvre bien l'éditeur.
        repository.respond(.success(favorite))
        #expect(await viewModel.openEditor(for: favorite) != nil)
    }

    // Petit correctif : le total et le nombre d'aliments d'un favori ne comptent plus les lignes archivées.
    @Test func listTotalLeavesArchivedLinesOut() async throws {
        let repository = FakeFavoriteMealRepository()
        repository.archive(foodID: FakeFoodCatalog.banana.id)
        let viewModel = favoritesViewModel(repository, meals: FakeMealRepository(clock: clock, meals: []))
        await viewModel.load()
        let breakfast = try #require(viewModel.favorites.first { $0.name == "Petit-déj avoine" })

        #expect(breakfast.lines.count == 3)
        #expect(breakfast.archivedLineCount == 1)
        #expect(breakfast.usableLines.map(\.foodID).contains(FakeFoodCatalog.banana.id) == false)
        let usable = breakfast.lines.filter { !$0.foodIsArchived }.map(\.currentValues).total
        #expect(FoodTestData.same(breakfast.usableTotals.kcal, usable.kcal))
        #expect(breakfast.usableTotals.kcal < breakfast.totals.kcal)

        // Le total affiché est celui du repas créé depuis ce favori.
        let editor = try #require(await viewModel.openEditor(for: breakfast))
        #expect(FoodTestData.same(editor.totals.kcal, breakfast.usableTotals.kcal))
    }
}
