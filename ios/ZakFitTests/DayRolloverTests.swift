import Foundation
import Synchronization
import Testing
@testable import ZakFit

// Horloge qu'un test fait avancer : l'app reste en mémoire pendant que minuit passe.
final class MovableClock: Clock {
    private let instant: Mutex<Date>

    init(_ instant: Date) {
        self.instant = Mutex(instant)
    }

    func now() -> Date { instant.withLock { $0 } }

    func set(_ date: Date) {
        instant.withLock { $0 = date }
    }
}

// Relecture logique I2 : après minuit, Repas et Historique quittent la veille s'ils montraient aujourd'hui.
@MainActor
struct DayRolloverTests {
    // Mardi 8/12 à 21 h à Paris, puis mercredi 9/12 à 8 h.
    private let evening = MealScreenSupport.instant("2026-12-08T20:00:00Z")
    private let morning = MealScreenSupport.instant("2026-12-09T07:00:00Z")

    private func meals(clock: MovableClock) -> (MealsViewModel, FakeMealRepository) {
        let repository = FakeMealRepository(clock: clock, meals: [])
        let viewModel = MealsViewModel(
            dayRepository: repository,
            mealRepository: repository,
            foodRepository: FakeFoodRepository(),
            favoriteRepository: FakeFavoriteMealRepository(),
            clock: clock,
            session: MealScreenSupport.session()
        )
        return (viewModel, repository)
    }

    // Le petit-déjeuner du matin part sur le nouveau jour, pas sur la veille.
    @Test func mealsShowingTodayFollowsTheNewDay() async {
        let clock = MovableClock(evening)
        let (viewModel, _) = meals(clock: clock)
        await viewModel.load()
        #expect(viewModel.day == LocalDate("2026-12-08")!)

        clock.set(morning)
        await viewModel.load()

        #expect(viewModel.day == LocalDate("2026-12-09")!)
        #expect(viewModel.state.loadedValue?.date == LocalDate("2026-12-09")!)
        let editor = viewModel.makeEditor()
        #expect(editor.eatenOn == LocalDate("2026-12-09")!)
        #expect(editor.mealType == .breakfast)
    }

    // Un jour passé choisi par les chevrons reste affiché : seul « aujourd'hui » suit le changement de jour.
    @Test func mealsShowingAPastDayStaysOnIt() async {
        let clock = MovableClock(evening)
        let (viewModel, _) = meals(clock: clock)
        viewModel.showPreviousDay()
        await viewModel.load()

        clock.set(morning)
        await viewModel.load()

        #expect(viewModel.day == LocalDate("2026-12-07")!)
    }

    // Dimanche soir sur la semaine en cours, lundi matin : la nouvelle semaine est lue.
    @Test func historyCurrentWeekFollowsTheNewWeek() async {
        let clock = MovableClock(MealScreenSupport.instant("2026-12-13T20:00:00Z"))
        let repository = RecordingHistoryRepository()
        let viewModel = HistoryViewModel(repository: repository, clock: clock, session: MealScreenSupport.session())
        await viewModel.load()

        clock.set(MealScreenSupport.instant("2026-12-14T07:00:00Z"))
        await viewModel.load()

        #expect(repository.requests.map(\.from) == ["2026-12-07", "2026-12-14"])
    }

    // Une semaine passée choisie reste affichée.
    @Test func historyPastWeekStaysOnIt() async {
        let clock = MovableClock(MealScreenSupport.instant("2026-12-13T20:00:00Z"))
        let repository = RecordingHistoryRepository()
        let viewModel = HistoryViewModel(repository: repository, clock: clock, session: MealScreenSupport.session())
        viewModel.showPrevious()
        await viewModel.load()

        clock.set(MealScreenSupport.instant("2026-12-14T07:00:00Z"))
        await viewModel.load()

        #expect(repository.requests.map(\.from) == ["2026-11-30", "2026-11-30"])
    }
}
