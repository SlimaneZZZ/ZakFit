import Foundation
import Synchronization
import Testing
@testable import ZakFit

// Dépôt d'historique qui note les requêtes et répond des périodes vides (ou une erreur).
final class RecordingHistoryRepository: HistoryRepository {
    struct Request: Equatable {
        let from: String
        let to: String
        let groupBy: HistoryGroupBy
    }

    private let state = Mutex<(requests: [Request], days: [LocalDate], failure: AppError?, day: HistoryDay?)>(([], [], nil, nil))

    var requests: [Request] { state.withLock { $0.requests } }
    var dayRequests: [LocalDate] { state.withLock { $0.days } }

    func setFailure(_ failure: AppError?) { state.withLock { $0.failure = failure } }
    func setDay(_ day: HistoryDay) { state.withLock { $0.day = day } }

    func summary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) async throws -> HistorySummary {
        let failure = state.withLock { state in
            state.requests.append(Request(from: from.description, to: to.description, groupBy: groupBy))
            return state.failure
        }
        if let failure { throw failure }
        let empty = HistoryPeriod(
            start: nil, end: nil, consumed: .zero, burnedKcal: 0, burnedIncomplete: false, sessions: 0,
            activityMinutes: 0, mealsCount: 0, daysLogged: 0, targetKcal: nil, daysWithTarget: 0
        )
        var periods: [HistoryPeriod] = []
        var date = from
        while date <= to {
            periods.append(HistoryPeriod(
                start: date, end: date, consumed: .zero, burnedKcal: 0, burnedIncomplete: false, sessions: 0,
                activityMinutes: 0, mealsCount: 0, daysLogged: 0, targetKcal: nil, daysWithTarget: 0
            ))
            date = date.adding(days: groupBy == .day ? 1 : 7)
        }
        return HistorySummary(from: from, to: to, groupBy: groupBy, periods: periods, totals: empty)
    }

    func day(_ date: LocalDate) async throws -> HistoryDay {
        let (failure, day) = state.withLock { state in
            state.days.append(date)
            return (state.failure, state.day)
        }
        if let failure { throw failure }
        return day ?? HistoryDay(
            date: date, meals: [], consumed: .zero, activities: [], burned: .zero,
            activeEnergyKcal: nil, calorieTarget: nil, weighIn: nil
        )
    }
}

@MainActor
struct HistoryViewModelTests {
    // 10 h UTC le mercredi 9 décembre 2026 : 11 h à Paris.
    private let clock = FixedClock(instant: MealScreenSupport.instant("2026-12-09T10:00:00Z"))

    private func makeViewModel(
        clock: FixedClock? = nil,
        session: SessionStore = MealScreenSupport.session()
    ) -> (HistoryViewModel, RecordingHistoryRepository) {
        let repository = RecordingHistoryRepository()
        return (HistoryViewModel(repository: repository, clock: clock ?? self.clock, session: session), repository)
    }

    @Test func weekAsksMondayToSundayByDayAndNoNextWeek() async {
        let (viewModel, repository) = makeViewModel()
        await viewModel.load()

        #expect(repository.requests == [.init(from: "2026-12-07", to: "2026-12-13", groupBy: .day)])
        #expect(!viewModel.canShowNext)
        #expect(viewModel.entries.count == 7)
        #expect(viewModel.entries.map(\.status) == [.finished, .finished, .today, .future, .future, .future, .future])
        #expect(viewModel.listedDays.map(\.date.description) == ["2026-12-09", "2026-12-08", "2026-12-07"])
    }

    @Test func previousWeekThenNextComesBack() async {
        let (viewModel, repository) = makeViewModel()
        viewModel.showPrevious()
        #expect(viewModel.canShowNext)
        await viewModel.load()
        #expect(repository.requests.last == .init(from: "2026-11-30", to: "2026-12-06", groupBy: .day))
        viewModel.showNext()
        #expect(viewModel.window == .week(monday: LocalDate("2026-12-07")!))
        viewModel.showNext()
        #expect(viewModel.window == .week(monday: LocalDate("2026-12-07")!))
    }

    @Test func monthAsksThe31DaysOfDecemberInOneCall() async {
        let (viewModel, repository) = makeViewModel()
        viewModel.setScope(.month)
        await viewModel.load()
        #expect(repository.requests == [.init(from: "2026-12-01", to: "2026-12-31", groupBy: .day)])
        #expect(viewModel.entries.count == 31)
        #expect(!viewModel.canShowNext)
        viewModel.showPrevious()
        await viewModel.load()
        #expect(repository.requests.last == .init(from: "2026-11-01", to: "2026-11-30", groupBy: .day))
    }

    @Test func rangeOfAWeekIsReadByDayAndHundredDaysByWeek() async {
        let (viewModel, repository) = makeViewModel()
        viewModel.showRange(from: LocalDate("2026-11-01")!, to: LocalDate("2026-11-07")!)
        await viewModel.load()
        #expect(repository.requests.last == .init(from: "2026-11-01", to: "2026-11-07", groupBy: .day))
        #expect(!viewModel.canShowNext)

        viewModel.showRange(from: LocalDate("2026-08-01")!, to: LocalDate("2026-11-08")!)
        await viewModel.load()
        #expect(repository.requests.last == .init(from: "2026-08-01", to: "2026-11-08", groupBy: .week))
        #expect(viewModel.entries.isEmpty)
        #expect(!viewModel.listedWeeks.isEmpty)

        viewModel.leaveRange()
        #expect(viewModel.window == .week(monday: LocalDate("2026-12-07")!))
    }

    @Test func rangeStopsAtTodayAnd366Days() {
        let (viewModel, _) = makeViewModel()
        viewModel.showRange(from: LocalDate("2026-12-01")!, to: LocalDate("2026-12-20")!)
        #expect(viewModel.window == .range(from: LocalDate("2026-12-01")!, to: LocalDate("2026-12-09")!))
        viewModel.showRange(from: LocalDate("2024-01-01")!, to: LocalDate("2026-12-09")!)
        #expect(viewModel.window.dayCount == 366)
        #expect(viewModel.window.to == LocalDate("2026-12-09"))
    }

    // 23 h 30 UTC le dimanche 6 : déjà lundi 7 à Paris (RG38).
    @Test func weekFollowsTheProfileTimeZone() async {
        let late = FixedClock(instant: MealScreenSupport.instant("2026-12-06T23:30:00Z"))
        let (paris, parisRepository) = makeViewModel(clock: late)
        await paris.load()
        #expect(parisRepository.requests.first?.from == "2026-12-07")

        let (newYork, newYorkRepository) = makeViewModel(clock: late, session: MealScreenSupport.session(timeZone: "America/New_York"))
        await newYork.load()
        #expect(newYorkRepository.requests.first?.from == "2026-11-30")
    }

    @Test func failedRefreshKeepsTheWeekShown() async {
        let (viewModel, repository) = makeViewModel()
        await viewModel.load()
        repository.setFailure(.network)
        await viewModel.load()
        #expect(viewModel.summary != nil)
        #expect(viewModel.refreshError == .network)

        repository.setFailure(nil)
        await viewModel.load()
        #expect(viewModel.refreshError == nil)
    }

    @Test func firstLoadFailureShowsTheError() async {
        let (viewModel, repository) = makeViewModel()
        repository.setFailure(.server)
        await viewModel.load()
        #expect(viewModel.state == .failed(.server))
    }

    @Test func expiredSessionEndsTheSession() async {
        let session = MealScreenSupport.session()
        let (viewModel, repository) = makeViewModel(session: session)
        repository.setFailure(.unauthorized)
        await viewModel.load()
        if case .signedIn = session.state {
            Issue.record("La session aurait dû prendre fin sur un 401.")
        }
    }
}
