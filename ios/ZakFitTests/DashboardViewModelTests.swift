import Foundation
import Synchronization
import Testing
@testable import ZakFit

@MainActor
struct DashboardViewModelTests {
    // 10 h UTC le 2 décembre : 11 h à Paris, comme l'horloge de l'oracle du backend.
    private let clock = FixedClock(instant: MealScreenSupport.instant("2026-12-02T10:00:00Z"))

    private func resolve(_ resource: LocalizedStringResource, in language: String = "fr") -> String {
        var resource = resource
        resource.locale = Locale(identifier: language)
        return String(localized: resource)
    }

    // Réponse de l'API décodée par APIDashboardRepository, référentiel des activités en mémoire.
    private func viewModel(
        json: String,
        session: SessionStore = MealScreenSupport.session()
    ) -> (DashboardViewModel, StubAPI) {
        let repository = StubbedDashboardRepository(json: json)
        let api = repository.api
        let viewModel = DashboardViewModel(
            repository: repository,
            activityRepository: FakeActivityRepository(clock: clock, catalog: DashboardFixtures.categories),
            clock: clock,
            session: session
        )
        return (viewModel, api)
    }

    @Test func morningOracle() async throws {
        let (viewModel, api) = viewModel(json: DashboardFixtures.morning)
        await viewModel.load()

        #expect(api.requests.first?.url?.path() == "/appios/dashboard")
        let calories = try #require(viewModel.calorieSummary)
        #expect(calories.consumedKcal == 756)
        #expect(calories.targetKcal == 2640)
        #expect(calories.remainingKcal == 1884)
        #expect(calories.excessKcal == nil)
        #expect(abs(calories.progress - 756.0 / 2640.0) < 0.0001)
        #expect(calories.activeEnergyKcal == 620)
        let macros = try #require(viewModel.dashboard?.macros)
        #expect(macros.map { DashboardFormat.percent($0.percent) } == [63, 21, 24])
        #expect(macros.map { DashboardFormat.whole($0.consumedG) } == ["63", "66", "26"])
        #expect(viewModel.insightCards.isEmpty)

        let line = try #require(viewModel.activityGoalLines.first)
        #expect(viewModel.activityGoalLines.count == 1)
        #expect(line.remaining == 75)
        #expect(line.fraction == 0.5)
        #expect(line.title.hasSuffix(" · Cardio"))
        let suggestion = try #require(line.suggestion)
        #expect(resolve(suggestion) == "75 min de course à pied pour atteindre ton objectif · 726 kcal")
        #expect(viewModel.activityGoalsAreWeekly)
        #expect(viewModel.error == nil)
        #expect(viewModel.displayedDate == LocalDate("2026-12-02")!)
    }

    @Test func eveningOracleShowsAlertsThenAdvice() async throws {
        let (viewModel, _) = viewModel(json: DashboardFixtures.evening)
        await viewModel.load()

        let cards = viewModel.insightCards
        #expect(cards.map(\.style) == [.warning, .warning, .warning, .advice, .advice, .advice])
        #expect(cards.map { resolve($0.text) } == [
            "Protéines : seulement 63 % de ton objectif",
            "Glucides : seulement 21 % de ton objectif",
            "Lipides : seulement 24 % de ton objectif",
            "Il te manque 36 g de protéines",
            "Il te manque 251 g de glucides",
            "Il te manque 83 g de lipides",
        ])
        // La suggestion suit, sous la barre de son objectif (décision D2).
        let suggestion = try #require(viewModel.activityGoalLines.first?.suggestion)
        #expect(resolve(suggestion).hasPrefix("75 min de course à pied"))
    }

    @Test func afterDinnerOracleShowsTheExcess() async throws {
        let (viewModel, _) = viewModel(json: DashboardFixtures.afterDinner)
        await viewModel.load()

        let calories = try #require(viewModel.calorieSummary)
        #expect(calories.remainingKcal == nil)
        #expect(calories.excessKcal == 116)
        #expect(calories.progress > 1)
        #expect(calories.burned.incomplete)
        let cards = viewModel.insightCards
        #expect(cards.map(\.style) == [.danger, .warning])
        #expect(cards.map { resolve($0.text) } == [
            "Objectif calorique dépassé de 116 kcal",
            "Lipides : 116 % de ton objectif",
        ])
    }

    @Test func emptyAccountShowsNoTargetAndNoCards() async throws {
        let (viewModel, _) = viewModel(json: DashboardFixtures.empty)
        await viewModel.load()

        let calories = try #require(viewModel.calorieSummary)
        #expect(calories.consumedKcal == 0)
        #expect(calories.targetKcal == nil)
        #expect(calories.progress == 0)
        #expect(calories.remainingKcal == nil && calories.excessKcal == nil)
        #expect(viewModel.dashboard?.macros.isEmpty == true)
        #expect(viewModel.insightCards.isEmpty)
        #expect(viewModel.activityGoalLines.isEmpty)
        #expect(viewModel.dashboard?.weekMinutes == 0)
    }

    @Test func suggestionWithoutReferentialSaysActivity() async throws {
        let activities = FakeActivityRepository(clock: clock, failure: .server)
        let viewModel = DashboardViewModel(
            repository: StubbedDashboardRepository(json: DashboardFixtures.morning),
            activityRepository: activities,
            clock: clock,
            session: MealScreenSupport.session()
        )
        await viewModel.load()
        let suggestion = try #require(viewModel.activityGoalLines.first?.suggestion)
        #expect(resolve(suggestion) == "75 min d'activité pour atteindre ton objectif · 726 kcal")
        #expect(viewModel.error == nil)
    }

    @Test func failureKeepsTheLastContentAndShowsTheError() async throws {
        let first = try await StubbedDashboardRepository(json: DashboardFixtures.morning).dashboard(on: nil)
        let repository = StubDashboardRepository([.success(first), .failure(.network)])
        let viewModel = DashboardViewModel(
            repository: repository,
            activityRepository: FakeActivityRepository(clock: clock, catalog: DashboardFixtures.categories),
            clock: clock,
            session: MealScreenSupport.session()
        )
        await viewModel.load()
        #expect(viewModel.dashboard == first)
        await viewModel.load()
        #expect(viewModel.dashboard == first)
        #expect(viewModel.error == .network)
        #expect(!viewModel.isLoading)
    }

    @Test func expiredSessionSignsOut() async throws {
        let session = MealScreenSupport.session()
        let viewModel = DashboardViewModel(
            repository: StubDashboardRepository([.failure(.unauthorized)]),
            activityRepository: FakeActivityRepository(clock: clock),
            clock: clock,
            session: session
        )
        await viewModel.load()
        #expect(session.state == .signedOut(.logIn(notice: .sessionExpired)))
        #expect(viewModel.error == nil)
    }

    @Test func staleResponseIsIgnored() async throws {
        let repository = GatedDashboardRepository()
        let viewModel = DashboardViewModel(
            repository: repository,
            activityRepository: FakeActivityRepository(clock: clock),
            clock: clock,
            session: MealScreenSupport.session()
        )
        let empty = try await StubbedDashboardRepository(json: DashboardFixtures.empty).dashboard(on: nil)
        let dinner = try await StubbedDashboardRepository(json: DashboardFixtures.afterDinner).dashboard(on: nil)

        let firstLoad = Task { await viewModel.load() }
        await repository.waitForCalls(1)
        let secondLoad = Task { await viewModel.load() }
        await repository.waitForCalls(2)
        // La seconde réponse arrive d'abord ; la première, dépassée, est ignorée.
        repository.respond(call: 1, .success(dinner))
        await secondLoad.value
        repository.respond(call: 0, .success(empty))
        await firstLoad.value
        #expect(viewModel.dashboard == dinner)
    }

    // Relecture D S5 : une requête annulée (onglet quitté) ne montre ni erreur ni bandeau, et garde le contenu.
    @Test func cancelledLoadShowsNoErrorAndKeepsTheContent() async throws {
        let first = try await StubbedDashboardRepository(json: DashboardFixtures.morning).dashboard(on: nil)
        let repository = CancellingDashboardRepository(first: first)
        let viewModel = DashboardViewModel(
            repository: repository,
            activityRepository: FakeActivityRepository(clock: clock, catalog: DashboardFixtures.categories),
            clock: clock,
            session: MealScreenSupport.session()
        )
        await viewModel.load()
        #expect(viewModel.dashboard == first)
        await viewModel.load()
        #expect(viewModel.dashboard == first)
        #expect(viewModel.error == nil)
        #expect(!viewModel.isLoading)

        // Premier chargement annulé : rien à afficher, mais aucune erreur.
        let empty = DashboardViewModel(
            repository: CancellingDashboardRepository(first: nil),
            activityRepository: FakeActivityRepository(clock: clock),
            clock: clock,
            session: MealScreenSupport.session()
        )
        await empty.load()
        #expect(empty.dashboard == nil)
        #expect(empty.error == nil)
        #expect(!empty.isLoading)
    }

    @Test func savingAMealFromThePlusButtonReloads() async throws {
        let repository = StubDashboardRepository([.failure(.network)])
        let saved = Mutex<Int>(0)
        let session = MealScreenSupport.session()
        let meals = FakeMealRepository(clock: clock)
        let viewModel = DashboardViewModel(
            repository: repository,
            activityRepository: FakeActivityRepository(clock: clock),
            clock: clock,
            session: session,
            mealEditorFactory: { onSaved in
                saved.withLock { $0 += 1 }
                return MealEditorViewModel(
                    mealType: .snack, eatenOn: LocalDate("2026-12-02")!, mealRepository: meals,
                    foodRepository: FakeFoodRepository(), clock: clock, session: session, onSaved: onSaved
                )
            }
        )
        let editor = try #require(viewModel.makeMealEditor())
        #expect(saved.withLock { $0 } == 1)
        #expect(editor.eatenOn == LocalDate("2026-12-02")!)
        #expect(editor.addLine(food: FakeFoodCatalog.banana, quantity: .grams(120)))
        #expect(await editor.save())
        #expect(repository.callCount == 1)
    }

    @Test func fakeSessionShowsAFilledDashboard() async throws {
        let environment = AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample))
        let viewModel = DashboardViewModel(environment: environment)
        await viewModel.load()
        let dashboard = try #require(viewModel.dashboard)
        #expect(dashboard.mealsCount == 2)
        #expect(dashboard.calorieTarget?.kcal == 2440)
        #expect(dashboard.macros.count == 3)
        #expect(!viewModel.activityGoalLines.isEmpty)
        #expect(viewModel.error == nil)
    }
}

// APIDashboardRepository branché sur un faux serveur gardé en vie avec lui.
private struct StubbedDashboardRepository: DashboardRepository {
    let api: StubAPI
    private let repository: APIDashboardRepository

    init(json: String) {
        api = StubAPI(status: 200, json: json)
        repository = APIDashboardRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
    }

    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        try await repository.dashboard(on: date)
    }
}

// Répond `first` au premier appel (s'il existe), puis lève `CancellationError`, comme une requête annulée.
private final class CancellingDashboardRepository: DashboardRepository {
    private let first: Mutex<Dashboard?>

    init(first: Dashboard?) {
        self.first = Mutex(first)
    }

    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        if let dashboard = first.withLock({ value -> Dashboard? in
            defer { value = nil }
            return value
        }) {
            return dashboard
        }
        throw CancellationError()
    }
}

// Réponses retenues jusqu'à ce que le test les libère, appel par appel.
private final class GatedDashboardRepository: DashboardRepository {
    private struct State {
        var continuations: [Int: CheckedContinuation<Result<Dashboard, AppError>, Never>] = [:]
        var calls = 0
    }

    private let state = Mutex(State())

    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        let result = await withCheckedContinuation { continuation in
            state.withLock { state in
                state.continuations[state.calls] = continuation
                state.calls += 1
            }
        }
        return try result.get()
    }

    func waitForCalls(_ count: Int) async {
        while state.withLock({ $0.calls }) < count {
            await Task.yield()
        }
    }

    func respond(call: Int, _ result: Result<Dashboard, AppError>) {
        let continuation = state.withLock { $0.continuations.removeValue(forKey: call) }
        continuation?.resume(returning: result)
    }
}
