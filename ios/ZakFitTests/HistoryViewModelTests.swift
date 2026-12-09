import Foundation
import Synchronization
import Testing
@testable import ZakFit

// Dépôt d'historique qui note les requêtes et répond des périodes vides (ou une erreur). Des jours peuvent recevoir
// un consommé, un nombre de repas et une cible ; une erreur peut ne viser qu'un regroupement (`day` ou `week`).
final class RecordingHistoryRepository: HistoryRepository {
    struct Request: Equatable, Hashable {
        let from: String
        let to: String
        let groupBy: HistoryGroupBy
    }

    struct DayValues: Sendable {
        let consumedKcal: Decimal
        let mealsCount: Int
        let targetKcal: Int?
    }

    private struct State {
        var requests: [Request] = []
        var days: [LocalDate] = []
        var failure: AppError?
        var failingGroupBy: HistoryGroupBy?
        var cancels = false
        var day: HistoryDay?
        var values: [LocalDate: DayValues] = [:]
    }

    private let state = Mutex(State())

    var requests: [Request] { state.withLock { $0.requests } }
    var dayRequests: [LocalDate] { state.withLock { $0.days } }

    func setFailure(_ failure: AppError?, onlyFor groupBy: HistoryGroupBy? = nil) {
        state.withLock {
            $0.failure = failure
            $0.failingGroupBy = groupBy
        }
    }
    func setDay(_ day: HistoryDay) { state.withLock { $0.day = day } }
    // Les lectures lèvent `CancellationError`, comme une requête annulée (onglet quitté, période changée).
    func setCancels(_ cancels: Bool) { state.withLock { $0.cancels = cancels } }
    func setValues(_ values: DayValues, on date: LocalDate) { state.withLock { $0.values[date] = values } }

    func summary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) async throws -> HistorySummary {
        let (failure, values, cancels) = state.withLock { state in
            state.requests.append(Request(from: from.description, to: to.description, groupBy: groupBy))
            let applies = state.failingGroupBy == nil || state.failingGroupBy == groupBy
            return (applies ? state.failure : nil, state.values, state.cancels)
        }
        if cancels { throw CancellationError() }
        if let failure { throw failure }
        let empty = HistoryPeriod(
            start: nil, end: nil, consumed: .zero, burnedKcal: 0, burnedIncomplete: false, sessions: 0,
            activityMinutes: 0, mealsCount: 0, daysLogged: 0, targetKcal: nil, daysWithTarget: 0
        )
        var periods: [HistoryPeriod] = []
        var date = from
        while date <= to {
            let value = groupBy == .day ? values[date] : nil
            let consumed = NutritionTotals(kcal: value?.consumedKcal ?? 0, proteinG: 0, carbsG: 0, fatG: 0)
            periods.append(HistoryPeriod(
                start: date, end: date, consumed: consumed, burnedKcal: 0, burnedIncomplete: false, sessions: 0,
                activityMinutes: 0, mealsCount: value?.mealsCount ?? 0, daysLogged: (value?.mealsCount ?? 0) > 0 ? 1 : 0,
                targetKcal: value?.targetKcal, daysWithTarget: value?.targetKcal == nil ? 0 : 1
            ))
            date = date.adding(days: groupBy == .day ? 1 : 7)
        }
        return HistorySummary(from: from, to: to, groupBy: groupBy, periods: periods, totals: empty)
    }

    func day(_ date: LocalDate) async throws -> HistoryDay {
        let (failure, day, cancels) = state.withLock { state in
            state.days.append(date)
            return (state.failure, state.day, state.cancels)
        }
        if cancels { throw CancellationError() }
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
        // Plage longue (H m3) : le graphique par semaine, et un second appel par jour pour la moyenne et l'objectif.
        // Les deux appels partent ensemble : leur ordre n'est pas fixé.
        #expect(Set(repository.requests.dropFirst()) == [
            .init(from: "2026-08-01", to: "2026-11-08", groupBy: .week),
            .init(from: "2026-08-01", to: "2026-11-08", groupBy: .day),
        ])
        #expect(repository.requests.count == 3)
        #expect(viewModel.summary?.groupBy == .week)
        #expect(viewModel.entries.isEmpty)
        #expect(!viewModel.listedWeeks.isEmpty)

        viewModel.leaveRange()
        #expect(viewModel.window == .week(monday: LocalDate("2026-12-07")!))
    }

    // H m3, oracle de la recherche (§ 3) : plage de 100 jours lue par semaine. Deux jours terminés, l'un à 2 300 sur
    // 2 440 (dans l'objectif), l'autre à 3 000 (hors objectif) ; aujourd'hui, avec un repas, ne compte pas.
    // Moyenne 2 650, 1 / 2 jours dans l'objectif. Avant le correctif : ni moyenne ni jours dans l'objectif.
    @Test func longRangeComputesAverageAndGoalDaysFromADailyCall() async throws {
        let (viewModel, repository) = makeViewModel()
        repository.setValues(.init(consumedKcal: 2300, mealsCount: 3, targetKcal: 2440), on: LocalDate("2026-10-12")!)
        repository.setValues(.init(consumedKcal: 3000, mealsCount: 4, targetKcal: 2440), on: LocalDate("2026-11-20")!)
        repository.setValues(.init(consumedKcal: 600, mealsCount: 1, targetKcal: 2440), on: LocalDate("2026-12-09")!)
        viewModel.showRange(from: LocalDate("2026-09-01")!, to: LocalDate("2026-12-09")!)
        #expect(viewModel.window.dayCount == 100)
        #expect(viewModel.window.groupBy == .week)

        await viewModel.load()

        #expect(viewModel.summary?.groupBy == .week)
        #expect(viewModel.hasLongRangeStats)
        #expect(try #require(viewModel.average) == 2650)
        #expect(viewModel.goalDays.inGoal == 1)
        #expect(viewModel.goalDays.withTarget == 2)
        // Le graphique et la liste restent par semaine : pas de jours, pas de ligne d'objectif.
        #expect(viewModel.entries.isEmpty)
        #expect(!viewModel.listedWeeks.isEmpty)

        // Retour à une semaine : lue par jour, en un seul appel, et ses propres chiffres.
        viewModel.leaveRange()
        let before = repository.requests.count
        await viewModel.load()
        #expect(repository.requests.count == before + 1)
        #expect(!viewModel.hasLongRangeStats)
        #expect(viewModel.average == nil)
    }

    // H m3 : l'appel par jour échoue seul → pas d'état partiel, l'erreur s'affiche comme pour l'appel principal.
    @Test func longRangeFailsWhenOnlyTheDailyCallFails() async {
        let (viewModel, repository) = makeViewModel()
        repository.setFailure(.server, onlyFor: .day)
        viewModel.showRange(from: LocalDate("2026-09-01")!, to: LocalDate("2026-12-09")!)
        await viewModel.load()
        #expect(viewModel.state == .failed(.server))

        // Contenu déjà affiché : il reste, le bandeau explique l'échec du rechargement.
        repository.setFailure(nil)
        await viewModel.load()
        #expect(viewModel.hasLongRangeStats)
        repository.setFailure(.network, onlyFor: .day)
        await viewModel.load()
        #expect(viewModel.summary != nil)
        #expect(viewModel.refreshError == .network)
    }

    // H m3 : le faux de l'aperçu et de la fausse session sert `groupBy=day` sur 100 jours. Ses 14 jours passés
    // (cible 2 440 depuis 30 jours) donnent la moyenne et « X / 14 jours dans l'objectif ».
    @Test func fakeHistoryServesHundredDaysByDay() async throws {
        let session = MealScreenSupport.session()
        let zone = TimeZone(identifier: "Europe/Paris")!
        let fake = FakeHistoryRepository(
            meals: FakeMealRepository(clock: clock, timeZone: zone, meals: []),
            activities: FakeActivityRepository(clock: clock, timeZone: zone, activities: []),
            clock: clock,
            timeZone: zone
        )
        let daily = try await fake.summary(from: LocalDate("2026-09-01")!, to: LocalDate("2026-12-09")!, groupBy: .day)
        #expect(daily.periods.count == 100)

        let viewModel = HistoryViewModel(repository: fake, clock: clock, session: session)
        viewModel.showRange(from: LocalDate("2026-09-01")!, to: LocalDate("2026-12-09")!)
        await viewModel.load()
        #expect(viewModel.summary?.groupBy == .week)
        #expect(viewModel.goalDays.withTarget == 14)
        #expect(viewModel.goalDays.inGoal > 0 && viewModel.goalDays.inGoal < 14)
        #expect(viewModel.average != nil)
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

    // MARK: Concurrence, 403 et annulation (relecture H m5)

    private func summary(_ from: String, _ to: String, _ groupBy: HistoryGroupBy) async throws -> HistorySummary {
        try await RecordingHistoryRepository().summary(from: LocalDate(from)!, to: LocalDate(to)!, groupBy: groupBy)
    }

    // Semaine précédente demandée, puis la semaine courante : la première réponse arrive en dernier et ne remplace rien.
    @Test func lateResponseOfAnOlderWeekIsIgnored() async throws {
        let repository = GatedHistoryRepository()
        let viewModel = HistoryViewModel(repository: repository, clock: clock, session: MealScreenSupport.session())
        let previous = try await summary("2026-11-30", "2026-12-06", .day)
        let current = try await summary("2026-12-07", "2026-12-13", .day)

        viewModel.showPrevious()
        let first = Task { await viewModel.load() }
        await repository.waitForCalls(1)
        viewModel.showNext()
        let second = Task { await viewModel.load() }
        await repository.waitForCalls(2)

        repository.summaries.gate(GatedHistoryRepository.key("2026-12-07", "2026-12-13", .day)).respond(.success(current))
        await second.value
        repository.summaries.gate(GatedHistoryRepository.key("2026-11-30", "2026-12-06", .day)).respond(.success(previous))
        await first.value

        #expect(viewModel.state == .loaded(current))
        #expect(viewModel.summary == current)
        #expect(viewModel.refreshError == nil)
    }

    // Plage longue (H m3) : les deux réponses d'une ancienne plage arrivent après celles de la nouvelle.
    @Test func lateResponsesOfAnOlderLongRangeAreIgnored() async throws {
        let repository = GatedHistoryRepository()
        let viewModel = HistoryViewModel(repository: repository, clock: clock, session: MealScreenSupport.session())
        let old = ("2026-06-01", "2026-09-30")
        let new = ("2026-09-01", "2026-12-09")

        viewModel.showRange(from: LocalDate(old.0)!, to: LocalDate(old.1)!)
        let first = Task { await viewModel.load() }
        await repository.waitForCalls(2)
        viewModel.showRange(from: LocalDate(new.0)!, to: LocalDate(new.1)!)
        let second = Task { await viewModel.load() }
        await repository.waitForCalls(4)

        for groupBy in [HistoryGroupBy.week, .day] {
            repository.summaries.gate(GatedHistoryRepository.key(new.0, new.1, groupBy))
                .respond(.success(try await summary(new.0, new.1, groupBy)))
        }
        await second.value
        for groupBy in [HistoryGroupBy.week, .day] {
            repository.summaries.gate(GatedHistoryRepository.key(old.0, old.1, groupBy))
                .respond(.success(try await summary(old.0, old.1, groupBy)))
        }
        await first.value

        #expect(viewModel.summary?.from == LocalDate(new.0))
        #expect(viewModel.dailyStatsSummary?.from == LocalDate(new.0))
        #expect(viewModel.dailyStatsSummary?.groupBy == .day)
        #expect(viewModel.hasLongRangeStats)
    }

    // 403 d'un compte bloqué (AccountStatusMiddleware) : retour à la connexion avec la raison, aucun bandeau.
    @Test func blockedAccountEndsTheSession() async {
        let session = MealScreenSupport.session()
        let (viewModel, repository) = makeViewModel(session: session)
        repository.setFailure(.forbidden(reason: "Ton compte est bloqué."))
        await viewModel.load()
        #expect(session.state == .signedOut(.logIn(notice: .accountRestricted(reason: "Ton compte est bloqué."))))
        #expect(viewModel.refreshError == nil)
        if case .failed = viewModel.state { Issue.record("Le 403 met fin à la session, sans erreur à l'écran.") }
    }

    // Annulation (changement de période, onglet quitté) : ni erreur ni bandeau, le contenu reste.
    @Test func cancelledLoadShowsNoError() async {
        let (viewModel, repository) = makeViewModel()
        await viewModel.load()
        let shown = viewModel.state
        repository.setCancels(true)
        await viewModel.load()
        #expect(viewModel.state == shown)
        #expect(viewModel.refreshError == nil)
    }
}
