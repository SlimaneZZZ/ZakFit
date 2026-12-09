import Foundation
import Synchronization
import Testing
@testable import ZakFit

@MainActor
struct ActivitiesViewModelTests {
    private func makeViewModel(
        repository: FakeActivityRepository? = nil,
        session: SessionStore? = nil
    ) -> (ActivitiesViewModel, FakeActivityRepository, SessionStore) {
        let repository = repository ?? FakeActivityRepository(clock: ActivityTestSupport.clock)
        let session = session ?? ActivityTestSupport.session()
        let viewModel = ActivitiesViewModel(
            repository: repository,
            healthService: UnavailableHealthService(),
            clock: ActivityTestSupport.clock,
            session: session,
            language: .fr
        )
        return (viewModel, repository, session)
    }

    @Test func activitiesAreGroupedByDayNewestFirst() async {
        let (viewModel, _, _) = makeViewModel()

        await viewModel.load()

        #expect(viewModel.sections.map(\.day) == [LocalDate("2026-12-08"), LocalDate("2026-12-06"), LocalDate("2026-12-04")])
        #expect(viewModel.sections.map(\.activities.count) == [1, 1, 1])
        #expect(viewModel.categories.map(\.code) == ["cardio", "walking", "strength"])
    }

    // Carte « Cette semaine » : la semaine ISO du mardi 8 décembre commence le lundi 7.
    @Test func weekSummaryCountsTheIsoWeek() async throws {
        let (viewModel, repository, _) = makeViewModel()

        await viewModel.load()

        #expect(viewModel.weekSummary == ActivityWeekSummary(activities: [repository.storedActivities[0]]))
        #expect(viewModel.weekSummary?.minutes == 45)
        #expect(viewModel.weekSummary?.sessions == 1)
        #expect(viewModel.weekSummary?.kcal == 520)
        let weekQuery = try #require(repository.queries.first { $0.per == 100 })
        #expect(weekQuery.from == LocalDate("2026-12-07"))
        #expect(weekQuery.to == ActivityTestSupport.today)
    }

    @Test func weekSummaryIsIncompleteWhenAnActivityHasNoCalories() {
        let summary = ActivityWeekSummary(activities: [
            ActivityTestSupport.activity(FakeActivityCatalog.running, hoursAgo: 1, minutes: 30, kcal: 300),
            ActivityTestSupport.activity(FakeActivityCatalog.walking, hoursAgo: 2, minutes: 20, kcal: nil, status: .unknown),
        ])
        #expect(summary.minutes == 50)
        #expect(summary.sessions == 2)
        #expect(summary.kcal == 300)
        #expect(summary.isIncomplete)
    }

    @Test func isoWeekMondayCrossesMonthsAndKeepsMonday() {
        #expect(LocalDate("2026-12-08")!.isoWeekMonday == LocalDate("2026-12-07"))
        #expect(LocalDate("2026-12-07")!.isoWeekMonday == LocalDate("2026-12-07"))
        #expect(LocalDate("2026-12-06")!.isoWeekMonday == LocalDate("2026-11-30"))
        #expect(LocalDate("2027-01-01")!.isoWeekMonday == LocalDate("2026-12-28"))
    }

    // RG32 : catégorie, période, durée minimale et tri arrivent dans la requête de la liste.
    @Test func filtersAreSentToTheRepository() async throws {
        let (viewModel, repository, _) = makeViewModel()
        viewModel.selectCategory(FakeActivityCatalog.cardioID)
        viewModel.filters.period = .last7Days
        viewModel.filters.minDuration = .min30
        viewModel.filters.sort = .duration

        await viewModel.load()

        let query = try #require(repository.queries.last { $0.per == ActivitiesViewModel.pageSize })
        #expect(query.categoryID == FakeActivityCatalog.cardioID)
        #expect(query.from == LocalDate("2026-12-02"))
        #expect(query.minDuration == 30)
        #expect(query.sort == .duration)
        #expect(query.page == 1)
        #expect(viewModel.activities.map(\.typeID) == [FakeActivityCatalog.running.id])
    }

    @Test func allDatesSendsNoPeriod() {
        let (viewModel, _, _) = makeViewModel()
        viewModel.filters.period = .all
        #expect(viewModel.query(page: 1).from == nil)
        #expect(viewModel.query(page: 1).minDuration == nil)
    }

    // Tri par durée : une seule liste, sans en-têtes de jour, les plus longues d'abord.
    @Test func durationSortShowsOneFlatSection() async {
        let (viewModel, _, _) = makeViewModel()
        viewModel.filters.sort = .duration

        await viewModel.load()

        #expect(viewModel.sections.count == 1)
        #expect(viewModel.sections.first?.day == nil)
        #expect(viewModel.activities.map(\.durationMin) == [50, 45, 30])
    }

    @Test func nextPageIsAppended() async {
        let activities = (0..<25).map { index in
            ActivityTestSupport.activity(FakeActivityCatalog.walking, hoursAgo: Double(index + 1), minutes: 20 + index)
        }
        let (viewModel, _, _) = makeViewModel(repository: FakeActivityRepository(clock: ActivityTestSupport.clock, activities: activities))

        await viewModel.load()
        #expect(viewModel.activities.count == 20)
        #expect(viewModel.hasMore)

        await viewModel.loadMore()
        #expect(viewModel.activities.count == 25)
        #expect(!viewModel.hasMore)
        #expect(Set(viewModel.activities.map(\.id)).count == 25)
    }

    // Oracle : une séance supprimée disparaît de la liste et du dépôt.
    @Test func deletedActivityLeavesTheListAndTheRepository() async throws {
        let (viewModel, repository, _) = makeViewModel()
        await viewModel.load()
        let target = try #require(viewModel.activities.first { $0.source == .manual })

        let deleted = await viewModel.delete(target)

        #expect(deleted)
        #expect(!viewModel.activities.contains { $0.id == target.id })
        #expect(!repository.storedActivities.contains { $0.id == target.id })
        #expect(viewModel.actionError == nil)
    }

    @Test func failedDeleteKeepsTheListAndShowsTheError() async throws {
        let (viewModel, repository, _) = makeViewModel()
        await viewModel.load()
        let target = try #require(viewModel.activities.first)
        repository.setFailure(.network)

        let deleted = await viewModel.delete(target)

        #expect(!deleted)
        #expect(viewModel.actionError == .network)
        #expect(viewModel.activities.contains { $0.id == target.id })
    }

    @Test func expiredSessionEndsTheSession() async {
        let repository = FakeActivityRepository(clock: ActivityTestSupport.clock, failure: .unauthorized)
        let (viewModel, _, session) = makeViewModel(repository: repository)

        await viewModel.load()

        #expect(session.state == .signedOut(.logIn(notice: .sessionExpired)))
        #expect(viewModel.state == .loading)
    }

    // Relecture du lot A, m4 : l'enregistrement rend la main (la feuille se ferme) avant la fin du rechargement.
    @Test(.timeLimit(.minutes(1))) func saveReturnsBeforeTheListReloads() async throws {
        let repository = HeldListActivityRepository(base: FakeActivityRepository(clock: ActivityTestSupport.clock))
        let viewModel = ActivitiesViewModel(
            repository: repository,
            healthService: UnavailableHealthService(),
            clock: ActivityTestSupport.clock,
            session: ActivityTestSupport.session(),
            language: .fr
        )
        await viewModel.load()
        let before = viewModel.activities.count

        repository.hold()
        let editor = viewModel.makeEditor()
        editor.selectType(FakeActivityCatalog.running)
        editor.durationText = "30"
        editor.kcalText = "250"
        #expect(await editor.save())
        // Liste encore affichée telle quelle pendant le rechargement.
        #expect(viewModel.activities.count == before)

        repository.release()
        let reload = try #require(viewModel.reloadTask)
        await reload.value
        #expect(viewModel.activities.count == before + 1)
    }

    @Test func networkFailureIsShown() async {
        let repository = FakeActivityRepository(clock: ActivityTestSupport.clock, failure: .network)
        let (viewModel, _, _) = makeViewModel(repository: repository)

        await viewModel.load()

        #expect(viewModel.state == .failed(.network))
    }
}

// Alerte de suppression d'une séance saisie déjà copiée dans Santé (relecture du lot A, m5) : texte traduit.
struct ActivityDeletionTextTests {
    @Test func healthCopyNoteIsTranslated() {
        var text = LocalizedStringResource("Cette action est définitive. Sa copie dans Santé reste.")
        text.locale = Locale(identifier: "en")
        #expect(String(localized: text) == "This can’t be undone. Its copy in the Health app stays.")
    }
}

// Dépôt dont les listes attendent `release()` après `hold()` : le rechargement reste en cours.
private final class HeldListActivityRepository: ActivityRepository {
    private struct State {
        var held = false
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let base: FakeActivityRepository
    private let state = Mutex(State())

    init(base: FakeActivityRepository) {
        self.base = base
    }

    func hold() {
        state.withLock { $0.held = true }
    }

    func release() {
        let waiting = state.withLock { state in
            state.held = false
            defer { state.waiting = [] }
            return state.waiting
        }
        waiting.forEach { $0.resume() }
    }

    func activities(_ query: ActivityQuery) async throws -> Page<Activity> {
        await withCheckedContinuation { continuation in
            let resumeNow = state.withLock { state in
                guard state.held else { return true }
                state.waiting.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
        return try await base.activities(query)
    }

    func categories() async throws -> [ActivityCategory] { try await base.categories() }
    func estimate(typeID: UUID, durationMin: Int) async throws -> ActivityEstimate {
        try await base.estimate(typeID: typeID, durationMin: durationMin)
    }
    func createActivity(_ draft: ActivityDraft) async throws -> Activity { try await base.createActivity(draft) }
    func updateActivity(id: UUID, _ changes: ActivityChanges) async throws -> Activity {
        try await base.updateActivity(id: id, changes)
    }
    func linkHealthWorkout(activityID: UUID, healthUUID: UUID) async throws -> Activity {
        try await base.linkHealthWorkout(activityID: activityID, healthUUID: healthUUID)
    }
    func deleteActivity(id: UUID) async throws { try await base.deleteActivity(id: id) }
}
