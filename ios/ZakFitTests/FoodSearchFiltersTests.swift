import Foundation
import Testing
@testable import ZakFit

// Recherche enrichie (lot 3) : compte des masqués, interrupteur des incompatibles (RG21), badges, pastilles,
// pages au défilement, contrôle du texte.
@MainActor
struct FoodSearchFiltersTests {
    private func makeViewModel(
        repository: FakeFoodRepository = FakeFoodRepository(),
        pageSize: Int = 20
    ) -> (FoodSearchViewModel, FakeFoodRepository) {
        let viewModel = FoodSearchViewModel(
            repository: repository,
            session: MealScreenSupport.session(),
            debounce: .zero,
            language: .fr,
            pageSize: pageSize
        )
        return (viewModel, repository)
    }

    private func foods(_ viewModel: FoodSearchViewModel) -> [FoodSummary] {
        guard case .loaded(let foods) = viewModel.state else { return [] }
        return foods
    }

    // Oracle : « arachide » ne montre rien tant que l'interrupteur est éteint, et le compte des masqués l'annonce.
    @Test func hiddenFoodsAreCountedBySecondCall() async throws {
        let (viewModel, repository) = makeViewModel()

        viewModel.text = "arachide"
        await viewModel.waitForScheduledSearch()

        #expect(viewModel.state == .loaded([]))
        #expect(viewModel.incompatibleCount == 1)
        let queries = repository.searchQueries
        #expect(queries.count == 2)
        let main = try #require(queries.first { $0.per == 20 })
        let count = try #require(queries.first { $0.per == 1 })
        #expect(!main.includeIncompatible)
        #expect(count == FoodSearchQuery(text: "arachide", includeIncompatible: true, onlyCustom: false, language: .fr, page: 1, per: 1))
    }

    @Test func noHiddenFoodGivesZero() async {
        let (viewModel, _) = makeViewModel()

        viewModel.text = "pain"
        await viewModel.waitForScheduledSearch()

        #expect(foods(viewModel).map(\.id) == [FakeFoodCatalog.wholemealSandwichBread.id])
        #expect(viewModel.incompatibleCount == 0)
    }

    // Oracle : l'interrupteur allumé, l'aliment apparaît avec le badge « Arachides · ton allergie ».
    @Test func switchShowsIncompatibleFoodsWithTheirBadge() async throws {
        let (viewModel, repository) = makeViewModel()
        viewModel.text = "arachide"
        await viewModel.waitForScheduledSearch()

        viewModel.includeIncompatible = true
        await viewModel.waitForScheduledSearch()

        let shown = foods(viewModel)
        #expect(shown.map(\.id) == [FakeFoodCatalog.peanutButter.id])
        let badges = CompatibilityBadge.badges(for: try #require(shown.first).compatibility)
        #expect(badges == [.allergen(code: "arachides")])
        #expect(badges.first?.isAlert == true)
        #expect(badges.first?.text == "Arachides · ton allergie")
        #expect(viewModel.incompatibleCount == 1)
        // 2e recherche : la principale avec les incompatibles, le compte sans.
        let last = Array(repository.searchQueries.suffix(2))
        #expect(last.contains { $0.per == 20 && $0.includeIncompatible })
        #expect(last.contains { $0.per == 1 && !$0.includeIncompatible })
    }

    // Oracle : un aliment avec porc porte le conflit « sans porc ».
    @Test func porkFoodCarriesTheNoPorkConflict() async throws {
        let (viewModel, _) = makeViewModel()
        viewModel.text = "jambon"
        await viewModel.waitForScheduledSearch()
        #expect(foods(viewModel).isEmpty)
        #expect(viewModel.incompatibleCount == 1)

        viewModel.includeIncompatible = true
        await viewModel.waitForScheduledSearch()

        let ham = try #require(foods(viewModel).first)
        let badges = CompatibilityBadge.badges(for: ham.compatibility)
        #expect(badges == [.diet(kind: .pork, code: "no_pork")])
        #expect(badges.first?.text == "Porc · ton régime sans porc")
    }

    @Test func noticesAreShownAsInformation() {
        let chicken = FakeFoodCatalog.chickenBreast.compatibility
        let badges = CompatibilityBadge.badges(for: chicken)
        #expect(badges == [.notice(.certificationUnknown)])
        #expect(badges.first?.chip == AllergenChipItem(text: "Certification non connue", kind: .notice))
    }

    @Test func myFoodsFilterSendsOnlyCustom() async throws {
        let (viewModel, repository) = makeViewModel()
        viewModel.text = "pa"
        await viewModel.waitForScheduledSearch()
        #expect(foods(viewModel).count > 1)

        viewModel.filter = .mine
        await viewModel.waitForScheduledSearch()

        #expect(foods(viewModel).map(\.id) == [FakeFoodCatalog.proteinPancakes.id])
        let main = try #require(repository.searchQueries.last { $0.per == 20 })
        #expect(main.onlyCustom)
        let count = try #require(repository.searchQueries.last { $0.per == 1 })
        #expect(count.onlyCustom)
    }

    // « Mes aliments » sans texte : une requête `onlyCustom=true` sans `search`, qui liste tous les aliments personnalisés.
    // « Tous » garde la règle des 2 à 100 caractères.
    @Test func myFoodsWithoutTextListsAllCustomFoods() async throws {
        let (viewModel, repository) = makeViewModel()
        viewModel.filter = .mine
        await viewModel.waitForScheduledSearch()

        let main = try #require(repository.searchQueries.last { $0.per == 20 })
        #expect(main.onlyCustom)
        #expect(main.text == nil)
        #expect(repository.searchQueries.filter { $0.per == 20 }.count == 1)
        #expect(foods(viewModel).map(\.id) == [FakeFoodCatalog.proteinPancakes.id])

        viewModel.filter = .all
        await viewModel.waitForScheduledSearch()
        #expect(viewModel.state == .idle)
        #expect(repository.searchQueries.filter { $0.per == 20 }.count == 1)

        // Un seul caractère reste trop court, même dans « Mes aliments ».
        viewModel.filter = .mine
        await viewModel.waitForScheduledSearch()
        viewModel.text = "p"
        await viewModel.waitForScheduledSearch()
        #expect(viewModel.textProblem == .tooShort)
        #expect(viewModel.state == .idle)
    }

    // Retour de la fiche : iOS a vidé le champ en fermant la recherche active ; le texte gardé revient, avec ses résultats.
    @Test func searchTextComesBackAfterTheDetail() async throws {
        let (viewModel, repository) = makeViewModel()
        viewModel.text = "riz"
        await viewModel.waitForScheduledSearch()
        let before = foods(viewModel).map(\.id)
        #expect(!before.isEmpty)

        viewModel.keepTextBeforeLeaving()
        let requests = repository.searchQueries.count
        viewModel.text = ""
        await viewModel.waitForScheduledSearch()
        // Texte gardé : rien ne part, les résultats restent derrière la fiche (relecture m3).
        #expect(foods(viewModel).map(\.id) == before)

        viewModel.restoreKeptText()
        await viewModel.waitForScheduledSearch()
        #expect(viewModel.text == "riz")
        #expect(foods(viewModel).map(\.id) == before)
        #expect(repository.searchQueries.count == requests)
        let last = try #require(repository.searchQueries.last { $0.per == 20 })
        #expect(last.text == "riz")

        // Rien de gardé : le retour suivant ne touche pas au texte.
        viewModel.text = "pomme"
        viewModel.restoreKeptText()
        #expect(viewModel.text == "pomme")
    }

    @Test func nextPagesAreLoadedWhileScrolling() async throws {
        let (viewModel, repository) = makeViewModel(repository: FakeFoodRepository(foods: FoodTestData.breads(count: 5)), pageSize: 2)
        viewModel.text = "pain"
        await viewModel.waitForScheduledSearch()
        #expect(foods(viewModel).map(\.name.fr) == ["Pain 1", "Pain 2"])
        #expect(viewModel.hasMore)

        await viewModel.loadMore()
        #expect(foods(viewModel).map(\.name.fr) == ["Pain 1", "Pain 2", "Pain 3", "Pain 4"])
        #expect(viewModel.hasMore)

        await viewModel.loadMore()
        #expect(foods(viewModel).count == 5)
        #expect(!viewModel.hasMore)

        // Plus rien à charger : aucune requête de plus.
        let before = repository.searchQueries.count
        await viewModel.loadMore()
        #expect(repository.searchQueries.count == before)
        let pages = repository.searchQueries.filter { $0.per == 2 }.map(\.page)
        #expect(pages == [1, 2, 3])
    }

    @Test func onlyTheLastRowTriggersTheNextPage() async throws {
        let (viewModel, repository) = makeViewModel(repository: FakeFoodRepository(foods: FoodTestData.breads(count: 3)), pageSize: 2)
        viewModel.text = "pain"
        await viewModel.waitForScheduledSearch()
        let shown = foods(viewModel)

        viewModel.loadMoreIfNeeded(after: try #require(shown.first))
        #expect(repository.searchQueries.filter { $0.page == 2 }.isEmpty)

        viewModel.loadMoreIfNeeded(after: try #require(shown.last))
        for _ in 0..<50 where foods(viewModel).count < 3 {
            await Task.yield()
        }
        #expect(foods(viewModel).count == 3)
    }

    @Test func newSearchStartsBackAtPageOne() async throws {
        let (viewModel, repository) = makeViewModel(repository: FakeFoodRepository(foods: FoodTestData.breads(count: 5)), pageSize: 2)
        viewModel.text = "pain"
        await viewModel.waitForScheduledSearch()
        await viewModel.loadMore()

        viewModel.text = "pain 5"
        await viewModel.waitForScheduledSearch()

        #expect(foods(viewModel).map(\.name.fr) == ["Pain 5"])
        #expect(!viewModel.hasMore)
        #expect(repository.searchQueries.last { $0.per == 2 }?.page == 1)
    }

    @Test func textMustCountFromTwoToOneHundredCharacters() async throws {
        let (viewModel, repository) = makeViewModel()

        viewModel.text = "a"
        #expect(viewModel.textProblem == .tooShort)

        viewModel.text = "  " + String(repeating: "a", count: 101) + " "
        await viewModel.waitForScheduledSearch()
        #expect(viewModel.textProblem == .tooLong)
        #expect(viewModel.state == .idle)
        #expect(repository.searchQueries.isEmpty)

        let hundred = String(repeating: "a", count: 100)
        viewModel.text = " " + hundred
        await viewModel.waitForScheduledSearch()
        #expect(viewModel.textProblem == nil)
        #expect(repository.searchQueries.first { $0.per == 20 }?.text == hundred)

        viewModel.text = ""
        #expect(viewModel.textProblem == nil)
        #expect(viewModel.state == .idle)
    }

    @Test func failedNextPageKeepsTheResults() async {
        let repository = FakeFoodRepository(foods: FoodTestData.breads(count: 3))
        let (viewModel, _) = makeViewModel(repository: repository, pageSize: 2)
        viewModel.text = "pain"
        await viewModel.waitForScheduledSearch()

        repository.setFailure(.network)
        await viewModel.loadMore()
        #expect(foods(viewModel).count == 2)
        #expect(viewModel.loadMoreError == .network)
        #expect(!viewModel.isLoadingMore)

        repository.setFailure(nil)
        await viewModel.retryLoadMore()
        #expect(foods(viewModel).count == 3)
        #expect(viewModel.loadMoreError == nil)
    }

    // Relecture m3 : « Mes aliments » et « pa », fiche ouverte puis refermée. iOS vide le champ en ouvrant la fiche ;
    // avant, la liste complète partait derrière (2 requêtes), puis « pa » au retour (2 de plus). Désormais : aucune.
    @Test func noRequestDuringTheDetailRoundTripOnMyFoods() async throws {
        let (viewModel, repository) = makeViewModel()
        viewModel.filter = .mine
        viewModel.text = "pa"
        await viewModel.waitForScheduledSearch()
        let shown = foods(viewModel).map(\.id)
        #expect(shown == [FakeFoodCatalog.proteinPancakes.id])
        let requests = repository.searchQueries.count

        viewModel.keepTextBeforeLeaving()
        viewModel.text = ""
        await viewModel.waitForScheduledSearch()
        #expect(repository.searchQueries.count == requests)
        #expect(foods(viewModel).map(\.id) == shown)

        viewModel.restoreKeptText()
        await viewModel.waitForScheduledSearch()
        #expect(viewModel.text == "pa")
        #expect(repository.searchQueries.count == requests)
        #expect(foods(viewModel).map(\.id) == shown)
    }

    // Relecture m3 : après une suppression, l'éditeur relance la recherche avant le retour (`searchNow`). Elle attend
    // le texte gardé, puis part une fois, avec lui, et non avec le champ vidé par iOS.
    @Test func refreshAskedWhileTheTextIsKeptLeavesWithTheKeptText() async throws {
        let (viewModel, repository) = makeViewModel()
        viewModel.filter = .mine
        viewModel.text = "pa"
        await viewModel.waitForScheduledSearch()
        let requests = repository.searchQueries.count

        viewModel.keepTextBeforeLeaving()
        viewModel.text = ""
        await viewModel.searchNow()
        #expect(repository.searchQueries.count == requests)

        viewModel.restoreKeptText()
        await viewModel.waitForScheduledSearch()
        let sent = repository.searchQueries.dropFirst(requests)
        #expect(sent.count == 2)
        #expect(sent.allSatisfy { $0.text == "pa" && $0.onlyCustom })
        #expect(foods(viewModel).map(\.id) == [FakeFoodCatalog.proteinPancakes.id])
    }

    // Relecture m2 : « Mes aliments » sans texte, tous les aliments personnels masqués (allergène du profil).
    // La vue ne dit pas « Aucun aliment à toi » : elle annonce les 2 masqués.
    @Test func myFoodsAllHiddenAreAnnouncedNotCalledMissing() async throws {
        let base = FakeFoodCatalog.foods.filter { !$0.isCustom }
        let hidden = [Self.customPeanutFood("Cookies cacahuète maison"), Self.customPeanutFood("Barre arachide maison")]
        let (viewModel, _) = makeViewModel(repository: FakeFoodRepository(foods: base + hidden))
        viewModel.filter = .mine
        await viewModel.waitForScheduledSearch()
        #expect(viewModel.state == .loaded([]))
        #expect(viewModel.incompatibleCount == 2)
        #expect(viewModel.emptyState == .customFoodsHidden(count: 2))

        viewModel.includeIncompatible = true
        await viewModel.waitForScheduledSearch()
        #expect(foods(viewModel).count == 2)
        #expect(viewModel.emptyState == nil)

        // Vraiment aucun aliment personnel : la vue vide d'origine.
        let (none, _) = makeViewModel(repository: FakeFoodRepository(foods: base))
        none.filter = .mine
        await none.waitForScheduledSearch()
        #expect(none.emptyState == .noCustomFood)

        // Avec un texte : « Aucun résultat pour « … » ».
        none.text = "zzz"
        await none.waitForScheduledSearch()
        #expect(none.emptyState == .noResult(text: "zzz"))
    }

    // Aliment personnel avec l'allergène « arachides » du profil de Zak : incompatible, donc masqué par défaut.
    private static func customPeanutFood(_ name: String) -> FoodDetail {
        let peanut = FakeFoodCatalog.peanutButter
        return FoodDetail(
            id: UUID(),
            ciqualCode: nil,
            name: LocalizedName(fr: name, en: nil),
            per100g: peanut.per100g,
            fiber100g: nil,
            alcohol100g: nil,
            containsMeat: false,
            containsPork: false,
            containsAnimalProduct: false,
            containsAlcohol: false,
            labelsVerified: false,
            isArchived: false,
            isCustom: true,
            foodGroup: nil,
            allergens: peanut.allergens,
            portions: [],
            compatibility: peanut.compatibility,
            createdAt: peanut.createdAt
        )
    }
}
