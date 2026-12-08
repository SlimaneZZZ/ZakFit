import Foundation
import Testing
@testable import ZakFit

// Courses (relecture du 08/12, M4) : une réponse arrivée en retard n'écrase jamais un état plus récent.
// Les dépôts retiennent chaque réponse jusqu'à ce que le test la libère, dans l'ordre choisi.
@MainActor
struct MealRaceTests {
    private let clock = FixedClock(instant: MealScreenSupport.instant("2026-12-07T10:00:00Z"))

    // Sonde P4 : la réponse du 06/12 arrive après celle du 07/12, l'écran reste sur le 07/12.
    @Test func lateDayResponseIsIgnored() async throws {
        let repository = GatedDayRepository()
        let viewModel = MealsViewModel(
            dayRepository: repository, mealRepository: FakeMealRepository(clock: clock, meals: []),
            foodRepository: FakeFoodRepository(), favoriteRepository: FakeFavoriteMealRepository(), clock: clock, session: MealScreenSupport.session()
        )
        let today = LocalDate("2026-12-07")!
        let yesterday = LocalDate("2026-12-06")!
        viewModel.showPreviousDay()
        let first = Task { await viewModel.load() }
        await letTaskStart()
        viewModel.showNextDay()
        let second = Task { await viewModel.load() }
        await letTaskStart()

        repository.gates.gate(today.description).respond(.success(MealDay(date: today, meals: [], consumed: .zero, calorieTarget: nil)))
        await second.value
        let lateMeal = FoodTestData.meal(.dinner, on: yesterday, lines: [], at: clock.now())
        repository.gates.gate(yesterday.description).respond(.success(MealDay(date: yesterday, meals: [lateMeal], consumed: .zero, calorieTarget: nil)))
        await first.value

        guard case .loaded(let day) = viewModel.state else {
            Issue.record("état \(viewModel.state)")
            return
        }
        #expect(day.date == today)
        #expect(day.meals.isEmpty)
        #expect(viewModel.day == today)
    }

    // Sonde P5 : la réponse de « pa » arrive après celle de « pain » ; résultats et compte des masqués restent ceux de « pain ».
    @Test func lateSearchResponseIsIgnored() async throws {
        let repository = GatedFoodRepository()
        let viewModel = FoodSearchViewModel(repository: repository, session: MealScreenSupport.session(), debounce: .zero, language: .fr)
        let bread = FakeFoodCatalog.wholemealSandwichBread.summary
        let banana = FakeFoodCatalog.banana.summary
        viewModel.text = "pa"
        await letTaskStart()
        viewModel.text = "pain"
        await letTaskStart()

        repository.respond(GatedFoodRepository.key("pain", per: 20), Page(items: [bread], page: 1, per: 20, total: 1))
        repository.respond(GatedFoodRepository.key("pain", per: 1, incompatible: true), Page(items: [bread], page: 1, per: 1, total: 3))
        await viewModel.waitForScheduledSearch()
        repository.respond(GatedFoodRepository.key("pa", per: 20), Page(items: [banana], page: 1, per: 20, total: 1))
        repository.respond(GatedFoodRepository.key("pa", per: 1, incompatible: true), Page(items: [banana], page: 1, per: 1, total: 9))
        await letTaskStart()

        guard case .loaded(let foods) = viewModel.state else {
            Issue.record("état \(viewModel.state)")
            return
        }
        #expect(foods.map(\.id) == [bread.id])
        #expect(viewModel.incompatibleCount == 2)
    }

    // La page 2 de « Tous » arrive après le passage à « Mes aliments » : elle n'est pas ajoutée aux nouveaux résultats.
    @Test func latePageTwoAfterAFilterChangeIsIgnored() async throws {
        let repository = GatedFoodRepository()
        let viewModel = FoodSearchViewModel(
            repository: repository, session: MealScreenSupport.session(), debounce: .zero, language: .fr, pageSize: 2
        )
        let breads = FoodTestData.breads(count: 3).map(\.summary)
        let mine = FakeFoodCatalog.proteinPancakes.summary
        viewModel.text = "pain"
        await letTaskStart()
        repository.respond(GatedFoodRepository.key("pain", per: 2), Page(items: Array(breads[0..<2]), page: 1, per: 2, total: 3))
        repository.respond(GatedFoodRepository.key("pain", per: 1, incompatible: true), Page(items: [breads[0]], page: 1, per: 1, total: 3))
        await viewModel.waitForScheduledSearch()
        #expect(viewModel.hasMore)

        // Page 2 demandée, puis changement de pastille avant sa réponse.
        let pageTwo = Task { await viewModel.loadMore() }
        await letTaskStart()
        #expect(viewModel.isLoadingMore)
        viewModel.filter = .mine
        await letTaskStart()
        repository.respond(GatedFoodRepository.key("pain", per: 2, onlyCustom: true), Page(items: [mine], page: 1, per: 2, total: 1))
        repository.respond(GatedFoodRepository.key("pain", per: 1, incompatible: true, onlyCustom: true), Page(items: [mine], page: 1, per: 1, total: 1))
        await viewModel.waitForScheduledSearch()

        repository.respond(GatedFoodRepository.key("pain", page: 2, per: 2), Page(items: [breads[2]], page: 2, per: 2, total: 3))
        await pageTwo.value

        guard case .loaded(let foods) = viewModel.state else {
            Issue.record("état \(viewModel.state)")
            return
        }
        #expect(foods.map(\.id) == [mine.id])
        #expect(!viewModel.hasMore)
        #expect(!viewModel.isLoadingMore)
        #expect(viewModel.incompatibleCount == 0)
    }

    // Même cas, mais la page 2 arrive pendant que « Mes aliments » charge encore : rien n'est ajouté non plus.
    @Test func latePageTwoDuringTheNewSearchIsIgnored() async throws {
        let repository = GatedFoodRepository()
        let viewModel = FoodSearchViewModel(
            repository: repository, session: MealScreenSupport.session(), debounce: .zero, language: .fr, pageSize: 2
        )
        let breads = FoodTestData.breads(count: 3).map(\.summary)
        let mine = FakeFoodCatalog.proteinPancakes.summary
        viewModel.text = "pain"
        await letTaskStart()
        repository.respond(GatedFoodRepository.key("pain", per: 2), Page(items: Array(breads[0..<2]), page: 1, per: 2, total: 3))
        repository.respond(GatedFoodRepository.key("pain", per: 1, incompatible: true), Page(items: [breads[0]], page: 1, per: 1, total: 3))
        await viewModel.waitForScheduledSearch()

        let pageTwo = Task { await viewModel.loadMore() }
        await letTaskStart()
        viewModel.filter = .mine
        await letTaskStart()
        repository.respond(GatedFoodRepository.key("pain", page: 2, per: 2), Page(items: [breads[2]], page: 2, per: 2, total: 3))
        await pageTwo.value
        #expect(viewModel.state == .loading)

        repository.respond(GatedFoodRepository.key("pain", per: 2, onlyCustom: true), Page(items: [mine], page: 1, per: 2, total: 1))
        repository.respond(GatedFoodRepository.key("pain", per: 1, incompatible: true, onlyCustom: true), Page(items: [mine], page: 1, per: 1, total: 1))
        await viewModel.waitForScheduledSearch()
        #expect(viewModel.state == .loaded([mine]))
    }
}
