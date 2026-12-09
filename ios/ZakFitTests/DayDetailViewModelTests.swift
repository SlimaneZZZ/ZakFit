import Foundation
import Testing
@testable import ZakFit

// Day detail (29:981) : statut U12, pourcentage de la cible du jour (RG52), mention « estimé » (RG31), aucun jour futur.
@MainActor
struct DayDetailViewModelTests {
    // 10 h UTC le mercredi 9 décembre 2026 : 11 h à Paris.
    private let clock = FixedClock(instant: MealScreenSupport.instant("2026-12-09T10:00:00Z"))

    private func target(_ kcal: Int) -> DayCalorieTarget {
        DayCalorieTarget(kcal: kcal, proteinG: 92, carbsG: 293, fatG: 100, mode: .computed, effectiveFrom: LocalDate("2026-11-01")!)
    }

    private func day(_ date: String, consumed: String, target: Int?, activities: [Activity] = []) -> HistoryDay {
        HistoryDay(
            date: LocalDate(date)!,
            meals: [],
            consumed: NutritionTotals(kcal: Decimal(string: consumed)!, proteinG: 98, carbsG: 301, fatG: 97),
            activities: activities,
            burned: BurnedSummary(kcal: 180, sessions: activities.count, minutes: 50, incomplete: false),
            activeEnergyKcal: nil,
            calorieTarget: target.map(self.target),
            weighIn: nil
        )
    }

    private func makeViewModel(
        date: String,
        day: HistoryDay?,
        session: SessionStore = MealScreenSupport.session()
    ) -> (DayDetailViewModel, RecordingHistoryRepository) {
        let repository = RecordingHistoryRepository()
        if let day { repository.setDay(day) }
        let viewModel = DayDetailViewModel(
            date: LocalDate(date)!,
            repository: repository,
            activityRepository: FakeActivityRepository(clock: clock),
            clock: clock,
            session: session
        )
        return (viewModel, repository)
    }

    // Figma : mardi 25 novembre, 2 520 sur 2 440 → « 103 % de l'objectif », en vert.
    @Test func finishedDayInGoalIsGreen() async throws {
        let strength = FakeActivityRepository.make(
            type: FakeActivityCatalog.strength, performedAt: MealScreenSupport.instant("2026-11-25T17:00:00Z"),
            durationMin: 50, kcal: 180, status: .estimated, source: .manual
        )
        let (viewModel, repository) = makeViewModel(date: "2026-11-25", day: day("2026-11-25", consumed: "2520", target: 2440, activities: [strength]))
        await viewModel.load()

        #expect(repository.dayRequests == [LocalDate("2026-11-25")!])
        let percent = try #require(viewModel.percentOfTarget)
        #expect(percent.rounded(scale: 0) == 103)
        #expect(viewModel.status == .inGoal)
        #expect(viewModel.burnedIsEstimated)
        // Le référentiel donne la difficulté de la séance (« Modérée »).
        #expect(viewModel.type(of: strength)?.difficulty == .moderate)
    }

    @Test func finishedDayOutOfGoalIsNotGreen() async {
        let (viewModel, _) = makeViewModel(date: "2026-11-25", day: day("2026-11-25", consumed: "2684.01", target: 2440))
        await viewModel.load()
        #expect(viewModel.status == .outOfGoal)
        #expect(!viewModel.burnedIsEstimated)
        // 110,0004 % : hors objectif, donc jamais « 110 % » à l'écran (relecture m1).
        #expect(viewModel.displayedPercent == 111)
    }

    @Test func percentJustUnderTheGoalIsRoundedDown() async {
        let (viewModel, _) = makeViewModel(date: "2026-11-25", day: day("2026-11-25", consumed: "2195.99", target: 2440))
        await viewModel.load()
        #expect(viewModel.status == .outOfGoal)
        #expect(viewModel.displayedPercent == 89)
    }

    @Test func percentOnTheBoundsStaysInGoal() async {
        let (viewModel, _) = makeViewModel(date: "2026-11-25", day: day("2026-11-25", consumed: "2684", target: 2440))
        await viewModel.load()
        #expect(viewModel.status == .inGoal)
        #expect(viewModel.displayedPercent == 110)
    }

    @Test func todayStaysNeutral() async {
        let (viewModel, _) = makeViewModel(date: "2026-12-09", day: day("2026-12-09", consumed: "2440", target: 2440))
        await viewModel.load()
        #expect(viewModel.status == .inProgress)
    }

    @Test func dayWithoutTargetHasNoPercent() async {
        let (viewModel, _) = makeViewModel(date: "2026-11-25", day: day("2026-11-25", consumed: "1200", target: nil))
        await viewModel.load()
        #expect(viewModel.percentOfTarget == nil)
        #expect(viewModel.status == nil)
    }

    @Test func futureDayIsNeverAsked() async {
        let (viewModel, repository) = makeViewModel(date: "2026-12-10", day: nil)
        await viewModel.load()
        #expect(repository.dayRequests.isEmpty)
        if case .failed = viewModel.state {} else { Issue.record("Un jour futur doit afficher une erreur, sans requête.") }
    }

    @Test func emptyDayLoadsWithoutCrash() async {
        let (viewModel, _) = makeViewModel(date: "2026-10-15", day: nil)
        await viewModel.load()
        #expect(viewModel.day?.isEmpty == true)
        #expect(viewModel.day?.burned == .zero)
    }

    // MARK: 403, session close et annulation (relecture H m5)

    @Test func blockedAccountEndsTheSession() async {
        let session = MealScreenSupport.session()
        let (viewModel, repository) = makeViewModel(date: "2026-11-25", day: nil, session: session)
        repository.setFailure(.forbidden(reason: "Ton compte est suspendu."))
        await viewModel.load()
        #expect(session.state == .signedOut(.logIn(notice: .accountRestricted(reason: "Ton compte est suspendu."))))
        #expect(viewModel.refreshError == nil)
        if case .failed = viewModel.state { Issue.record("Le 403 met fin à la session, sans erreur à l'écran.") }
    }

    // La réponse arrive après la déconnexion : elle ne s'affiche pas.
    @Test func responseAfterLogOutIsIgnored() async {
        let session = MealScreenSupport.session()
        let repository = GatedHistoryRepository()
        let viewModel = DayDetailViewModel(
            date: LocalDate("2026-11-25")!,
            repository: repository,
            activityRepository: FakeActivityRepository(clock: clock),
            clock: clock,
            session: session
        )
        let load = Task { await viewModel.load() }
        await repository.waitForCalls(1)
        session.logOut()
        repository.days.gate("2026-11-25").respond(.success(day("2026-11-25", consumed: "2520", target: 2440)))
        await load.value
        #expect(viewModel.day == nil)
    }

    @Test func cancelledLoadShowsNoError() async {
        let (viewModel, repository) = makeViewModel(date: "2026-11-25", day: day("2026-11-25", consumed: "2520", target: 2440))
        await viewModel.load()
        #expect(viewModel.day != nil)
        repository.setCancels(true)
        await viewModel.load()
        #expect(viewModel.day != nil)
        #expect(viewModel.refreshError == nil)
    }
}
