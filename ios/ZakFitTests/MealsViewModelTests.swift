import Foundation
import Testing
@testable import ZakFit

@MainActor
struct MealsViewModelTests {
    // 10 h UTC le 7 décembre : 11 h à Paris.
    private let clock = FixedClock(instant: MealScreenSupport.instant("2026-12-07T10:00:00Z"))
    private let today = LocalDate("2026-12-07")!

    private func makeViewModel(
        repository: FakeMealRepository? = nil,
        clock: FixedClock? = nil,
        session: SessionStore = MealScreenSupport.session()
    ) -> (MealsViewModel, FakeMealRepository, SessionStore) {
        let clock = clock ?? self.clock
        let repository = repository ?? FakeMealRepository(clock: clock)
        let viewModel = MealsViewModel(
            dayRepository: repository,
            mealRepository: repository,
            foodRepository: FakeFoodRepository(),
            favoriteRepository: FakeFavoriteMealRepository(),
            clock: clock,
            session: session
        )
        return (viewModel, repository, session)
    }

    @Test func mealsAreGroupedByTypeInTheOrderOfTheDay() async throws {
        let (viewModel, repository, _) = makeViewModel()
        // Une collation créée avant le petit-déjeuner reste après le déjeuner.
        _ = try await repository.createMeal(MealDraft(mealType: .snack, eatenOn: today, lines: [
            MealLineInput(foodID: FakeFoodCatalog.banana.id, quantity: .grams(120)),
        ]), origin: .manual)

        await viewModel.load()

        #expect(viewModel.sections.map(\.mealType) == [.breakfast, .lunch, .dinner, .snack])
        #expect(viewModel.sections.map(\.meals.count) == [1, 1, 0, 1])
        #expect(viewModel.sections.allSatisfy { section in section.meals.allSatisfy { $0.mealType == section.mealType } })
    }

    @Test func emptyDayShowsFourEmptyPlaces() async {
        let (viewModel, _, _) = makeViewModel(repository: FakeMealRepository(clock: clock, meals: []))

        await viewModel.load()

        #expect(viewModel.sections.count == 4)
        #expect(viewModel.sections.allSatisfy { $0.meals.isEmpty })
        #expect(viewModel.summary == DaySummary(consumedKcal: 0, targetKcal: 2440))
    }

    @Test func summaryShowsConsumedFacingTheTarget() async throws {
        let (viewModel, repository, _) = makeViewModel()

        await viewModel.load()

        let day = try await repository.day(today)
        #expect(viewModel.summary == DaySummary(consumedKcal: day.consumed.kcal, targetKcal: 2440))
        #expect(day.consumed.kcal > 0)
    }

    @Test func summaryWithoutGoalHasNoTarget() async throws {
        let repository = FakeMealRepository(clock: clock)
        repository.setCalorieTarget(nil)
        let (viewModel, _, _) = makeViewModel(repository: repository)

        await viewModel.load()

        let summary = try #require(viewModel.summary)
        #expect(summary.targetKcal == nil)
        #expect(summary.consumedKcal > 0)
    }

    @Test func nextDayIsBlockedOnToday() async {
        let (viewModel, _, _) = makeViewModel()
        #expect(viewModel.day == today)
        #expect(viewModel.isShowingToday)
        #expect(!viewModel.canShowNextDay)

        viewModel.showNextDay()
        #expect(viewModel.day == today)

        viewModel.showPreviousDay()
        #expect(viewModel.day == LocalDate("2026-12-06"))
        #expect(viewModel.canShowNextDay)
        await viewModel.load()
        #expect(viewModel.summary?.consumedKcal == 0)

        viewModel.showNextDay()
        #expect(viewModel.day == today)
        #expect(!viewModel.canShowNextDay)
        viewModel.showNextDay()
        #expect(viewModel.day == today)
    }

    // 23 h 30 UTC le 7 décembre : il est 0 h 30 le 8 à Paris, mais encore le 7 à New York.
    @Test func todayFollowsTheProfileTimeZone() async {
        let lateClock = FixedClock(instant: MealScreenSupport.instant("2026-12-07T23:30:00Z"))
        let paris = TimeZone(identifier: "Europe/Paris")!
        let (inParis, _, _) = makeViewModel(
            repository: FakeMealRepository(clock: lateClock, timeZone: paris),
            clock: lateClock,
            session: MealScreenSupport.session(timeZone: "Europe/Paris")
        )
        #expect(inParis.today == LocalDate("2026-12-08"))
        #expect(inParis.day == LocalDate("2026-12-08"))
        #expect(!inParis.canShowNextDay)
        await inParis.load()
        guard case .loaded(let day) = inParis.state else {
            Issue.record("État attendu : loaded, obtenu \(inParis.state)")
            return
        }
        #expect(day.date == LocalDate("2026-12-08"))

        let (inNewYork, _, _) = makeViewModel(
            clock: lateClock,
            session: MealScreenSupport.session(timeZone: "America/New_York")
        )
        #expect(inNewYork.day == LocalDate("2026-12-07"))
    }

    @Test func networkErrorIsShown() async {
        let (viewModel, _, session) = makeViewModel(repository: FakeMealRepository(clock: clock, failure: .network))

        await viewModel.load()

        #expect(viewModel.state == .failed(.network))
        #expect(viewModel.sections.isEmpty)
        #expect(session.state == .signedIn(MealScreenSupport.profile()))
    }

    @Test func expiredSessionReturnsToLogIn() async {
        let (viewModel, _, session) = makeViewModel(repository: FakeMealRepository(clock: clock, failure: .unauthorized))

        await viewModel.load()

        #expect(session.state == .signedOut(.logIn(notice: .sessionExpired)))
        #expect(viewModel.state == .loading)
    }

    // Oracle du lot : une collation de 150 g → la carte apparaît et le bandeau augmente de la valeur de la ligne.
    @Test func creatingAMealReloadsTheDay() async throws {
        let (viewModel, repository, _) = makeViewModel()
        await viewModel.load()
        let before = try #require(viewModel.summary).consumedKcal
        #expect(viewModel.sections.first { $0.mealType == .snack }?.meals.isEmpty == true)

        let editor = viewModel.makeEditor(mealType: .snack)
        let banana = FakeFoodCatalog.banana
        #expect(editor.addLine(food: banana, quantity: .grams(150)))
        let saved = await editor.save()

        #expect(saved)
        #expect(repository.createCallCount == 1)
        let snack = try #require(viewModel.sections.first { $0.mealType == .snack }?.meals.first)
        let lineKcal = banana.per100g.line(grams: 150).kcal
        #expect(snack.totals.kcal == lineKcal)
        #expect(viewModel.summary?.consumedKcal == before + lineKcal)
    }

    @Test func mealSavedOnAPastDayShowsThatDay() async throws {
        let (viewModel, _, _) = makeViewModel()
        await viewModel.load()
        let editor = viewModel.makeEditor(mealType: .dinner)
        editor.setDay(today.adding(days: -2))
        editor.addLine(food: FakeFoodCatalog.cookedWhiteRice, quantity: .grams(200))

        #expect(await editor.save())

        #expect(viewModel.day == LocalDate("2026-12-05"))
        #expect(viewModel.sections.first { $0.mealType == .dinner }?.meals.count == 1)
    }

    @Test func suggestedTypeFollowsTheHourOfTheProfile() {
        // 11 h à Paris : déjeuner.
        let (viewModel, _, _) = makeViewModel()
        #expect(viewModel.suggestedMealType == .lunch)
        #expect(viewModel.makeEditor().mealType == .lunch)
        viewModel.showPreviousDay()
        #expect(viewModel.suggestedMealType == .breakfast)
    }

    @Test func energyIsShownAsWholeKilocalories() {
        #expect(NutritionFormat.kcal(Decimal(string: "225.5")!) == "226")
        #expect(NutritionFormat.kcal(Decimal(string: "97.49")!) == "97")
        #expect(NutritionFormat.decimal(from: "52,5") == Decimal(string: "52.5"))
        #expect(NutritionFormat.decimal(from: " 150 ") == 150)
        #expect(NutritionFormat.decimal(from: "1,2,3") == nil)
        #expect(NutritionFormat.decimal(from: "abc") == nil)
    }
}
