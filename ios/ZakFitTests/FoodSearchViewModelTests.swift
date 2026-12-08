import Foundation
import Testing
@testable import ZakFit

@MainActor
struct FoodSearchViewModelTests {
    private func makeViewModel(
        repository: FakeFoodRepository = FakeFoodRepository(),
        debounce: Duration = .milliseconds(50)
    ) -> (FoodSearchViewModel, FakeFoodRepository) {
        (FoodSearchViewModel(repository: repository, session: MealScreenSupport.session(), debounce: debounce, language: .fr), repository)
    }

    @Test func oneCharacterDoesNotSearch() async {
        let (viewModel, repository) = makeViewModel()

        viewModel.text = " p "
        await viewModel.waitForScheduledSearch()

        #expect(viewModel.state == .idle)
        #expect(repository.searchQueries.isEmpty)
    }

    // Saisie rapide : les recherches précédentes sont annulées, une seule requête part.
    @Test func fastTypingSendsOneRequest() async throws {
        let (viewModel, repository) = makeViewModel()

        viewModel.text = "pa"
        viewModel.text = "pai"
        viewModel.text = "pain "
        await viewModel.waitForScheduledSearch()

        // Une seule recherche part (la page de 20 résultats), avec le 2e appel du compte des masqués (lot 3).
        let pageQueries = repository.searchQueries.filter { $0.per == 20 }
        #expect(pageQueries.count == 1)
        #expect(repository.searchQueries.count == 2)
        let query = try #require(pageQueries.first)
        #expect(query == FoodSearchQuery(text: "pain", includeIncompatible: false, onlyCustom: false, language: .fr, page: 1, per: 20))
        guard case .loaded(let foods) = viewModel.state else {
            Issue.record("État attendu : loaded, obtenu \(viewModel.state)")
            return
        }
        #expect(foods.map(\.id) == [FakeFoodCatalog.wholemealSandwichBread.id])
    }

    @Test func incompatibleFoodsStayHidden() async {
        let (viewModel, _) = makeViewModel(debounce: .zero)

        viewModel.text = "arachide"
        await viewModel.waitForScheduledSearch()

        #expect(viewModel.state == .loaded([]))
    }

    @Test func erasingTheTextClearsTheResults() async {
        let (viewModel, repository) = makeViewModel(debounce: .zero)
        viewModel.text = "riz"
        await viewModel.waitForScheduledSearch()

        viewModel.text = "r"

        #expect(viewModel.state == .idle)
        #expect(repository.searchQueries.filter { $0.per == 20 }.count == 1)
    }

    @Test func errorIsShown() async {
        let (viewModel, _) = makeViewModel(repository: FakeFoodRepository(failure: .actionDenied), debounce: .zero)

        viewModel.text = "pain"
        await viewModel.searchNow()

        #expect(viewModel.state == .failed(.actionDenied))
    }
}
