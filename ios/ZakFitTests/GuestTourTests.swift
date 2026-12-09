import Foundation
import Testing
@testable import ZakFit

// Visite sans compte (cas « Découvrir l'app ») : environnement d'exemple sans réseau, données qui concordent,
// écritures arrêtées par la règle unique, sortie sans jeton.

// Mercredi 9 décembre 2026, 19 h 30 à Paris : le soir, pour que le tableau de bord calcule aussi ses conseils.
private let paris = TimeZone(identifier: "Europe/Paris")!
private let evening = FixedClock(instant: Date(timeIntervalSince1970: 1_796_841_000))

@MainActor
struct GuestTourEnvironmentTests {
    // Types qui parlent au réseau, au Trousseau, à Santé ou aux notifications : aucun ne doit se trouver dans la visite.
    private static let forbiddenTypes = ["APIClient", "KeychainTokenStore", "HealthKitService", "LocalNotificationScheduler", "URLSession"]

    // Parcourt les valeurs gardées par l'environnement (dépôts, services, session) jusqu'à quelques niveaux.
    private func typeNames(in value: Any, depth: Int = 4) -> [String] {
        let mirror = Mirror(reflecting: value)
        var names = [String(describing: mirror.subjectType)]
        guard depth > 0 else { return names }
        for child in mirror.children {
            names += typeNames(in: child.value, depth: depth - 1)
        }
        return names
    }

    @Test func guestEnvironmentHoldsNoAPIClientNorKeychainNorHealthKit() {
        let environment = AppEnvironment.guestTour(clock: evening, timeZone: paris)
        let names = typeNames(in: environment)
        for forbidden in Self.forbiddenTypes {
            #expect(!names.contains { $0.contains(forbidden) }, "\(forbidden) trouvé dans l'environnement de la visite.")
        }
        #expect(!names.contains { $0.hasPrefix("API") }, "Un dépôt de l'API est dans la visite : \(names.filter { $0.hasPrefix("API") })")
        #expect(names.contains("SampleMealRepository"))
        #expect(environment.isGuestTour)
        #expect(!environment.healthService.isAvailable)
    }

    @Test func guestSessionIsOpenOnTheSampleProfileWithoutToken() throws {
        let environment = AppEnvironment.guestTour(clock: evening, timeZone: paris)
        #expect(environment.session.state == .signedIn(SampleData.profile(timeZone: paris)))
        #expect(try environment.tokenStore.readToken() == nil)
        try environment.tokenStore.saveToken("jwt")
        #expect(try environment.tokenStore.readToken() == nil, "La visite ne garde jamais de jeton.")
    }

    // Chaque onglet se charge sur les dépôts d'exemple, sans erreur.
    @Test func everyTabLoadsFromTheSampleRepositories() async throws {
        let environment = AppEnvironment.guestTour(clock: evening, timeZone: paris)
        let today = LocalDate(evening.now(), in: paris)

        let dashboard = DashboardViewModel(environment: environment)
        await dashboard.load()
        #expect(dashboard.error == nil)
        #expect(dashboard.dashboard?.mealsCount == 4)

        let meals = MealsViewModel(
            dayRepository: environment.dayRepository,
            mealRepository: environment.mealRepository,
            foodRepository: environment.foodRepository,
            favoriteRepository: environment.favoriteMealRepository,
            clock: environment.clock,
            session: environment.session
        )
        await meals.load()
        #expect(meals.state.loadedValue?.meals.map(\.mealType) == MealType.allCases)

        let activities = ActivitiesViewModel(
            repository: environment.activityRepository,
            healthService: environment.healthService,
            clock: environment.clock,
            session: environment.session
        )
        await activities.load()
        #expect(activities.state.loadedValue?.count == 2)

        let goals = GoalsViewModel(environment: environment)
        await goals.load()
        let overview = try #require(goals.overview)
        #expect(overview.calorieGoal?.effectiveKcal == SampleData.targetKcal)
        #expect(goals.currentActivityGoals.count == 2)
        #expect(overview.latestWeighIn?.weightKg == SampleData.weightKg)
        #expect(overview.reminders.allSatisfy { !$0.isEnabled }, "Aucun rappel n'est activé pendant la visite.")

        let history = HistoryViewModel(repository: environment.historyRepository, clock: environment.clock, session: environment.session)
        await history.load()
        #expect(history.state.loadedValue != nil)

        let day = DayDetailViewModel(
            date: today,
            repository: environment.historyRepository,
            activityRepository: environment.activityRepository,
            clock: environment.clock,
            session: environment.session
        )
        await day.load()
        #expect(day.state.loadedValue?.meals.count == 4)
    }
}

// Les chiffres d'Aujourd'hui, de Repas, d'Objectifs et de l'Historique viennent des mêmes données d'exemple.
@MainActor
struct SampleDataConsistencyTests {
    private let environment = AppEnvironment.guestTour(clock: evening, timeZone: paris)
    private var today: LocalDate { LocalDate(evening.now(), in: paris) }

    @Test func todayTotalIsTheSumOfTodaysSampleMeals() async throws {
        let dashboard = try await environment.dashboardRepository.dashboard(on: nil)
        let mealDay = try await environment.dayRepository.day(today)
        let historyDay = try await environment.historyRepository.day(today)

        // Un repas par moment de la journée, aujourd'hui.
        #expect(Set(mealDay.meals.map(\.mealType)) == Set(MealType.allCases))
        #expect(mealDay.meals.allSatisfy { $0.eatenOn == today })
        let sum = mealDay.meals.map(\.totals).total
        #expect(dashboard.consumed == sum)
        #expect(mealDay.consumed == sum)
        #expect(historyDay.consumed == sum)
        // Chaque repas est la somme de ses lignes (RG26).
        for meal in mealDay.meals {
            #expect(meal.totals == meal.lines.map(\.values).total)
        }
    }

    @Test func calorieTargetIsTheSameEverywhere() async throws {
        let goal = try #require(try await environment.calorieGoalRepository.fetchCalorieGoal())
        let dashboard = try await environment.dashboardRepository.dashboard(on: nil)
        let mealDay = try await environment.dayRepository.day(today)
        let historyDay = try await environment.historyRepository.day(today)
        let week = try await environment.historyRepository.summary(from: today.adding(days: -6), to: today, groupBy: .day)

        #expect(goal.effectiveKcal == SampleData.targetKcal)
        #expect(dashboard.calorieTarget?.kcal == goal.effectiveKcal)
        #expect(mealDay.calorieTarget?.kcal == goal.effectiveKcal)
        #expect(historyDay.calorieTarget?.kcal == goal.effectiveKcal)
        #expect(week.periods.allSatisfy { $0.targetKcal == goal.effectiveKcal })
        #expect(dashboard.macros.map(\.targetG) == [goal.proteinG, goal.carbsG, goal.fatG])
    }

    // Une semaine d'historique : chaque jour reprend les repas de l'écran Repas, le total en est la somme.
    @Test func weekOfHistoryMatchesTheMealsOfEachDay() async throws {
        let week = try await environment.historyRepository.summary(from: today.adding(days: -6), to: today, groupBy: .day)
        #expect(week.periods.count == 7)
        var total = NutritionTotals.zero
        for period in week.periods {
            let date = try #require(period.start)
            let mealDay = try await environment.dayRepository.day(date)
            #expect(period.consumed == mealDay.consumed, "Jour \(date)")
            #expect(period.mealsCount == 4)
            total = total + mealDay.consumed
        }
        #expect(week.totals.consumed == total)
        #expect(week.totals.daysLogged == 7)
        #expect(week.totals.targetKcal == SampleData.targetKcal * 7)
        // Avant la semaine d'exemple, rien.
        let before = try await environment.historyRepository.day(today.adding(days: -7))
        #expect(before.isEmpty)
    }

    // Deux séances, deux objectifs d'activité, une pesée, un objectif calorique ; même progression partout.
    @Test func activityGoalsShowTheSameProgressOnTodayAndGoals() async throws {
        let dashboard = try await environment.dashboardRepository.dashboard(on: nil)
        let progress = try await environment.activityGoalRepository.fetchProgress()
        let goals = try await environment.activityGoalRepository.fetchActivityGoals()
        let sessions = try await environment.activityRepository.activities(ActivityQuery(per: 100)).items
        let weighIns = try await environment.weighInRepository.fetchWeighIns(from: today.adding(days: -365), to: today)

        #expect(sessions.count == 2)
        #expect(goals.count == 2)
        #expect(weighIns.count == 1)
        for line in dashboard.activityGoals {
            let goalProgress = try #require(progress.first { $0.goalID == line.id })
            #expect(goalProgress.achieved == line.achievedValue)
            #expect(goalProgress.percent == line.percent)
        }
        // Les kcal brûlées du jour sont celles des séances du jour.
        let todaySessions = sessions.filter { $0.performedOn == today }
        #expect(dashboard.burned.kcal == todaySessions.compactMap(\.kcal).reduce(0, +))
        #expect(dashboard.burned.sessions == todaySessions.count)
    }

    // Les dates suivent l'horloge : un autre jour, d'autres dates, jamais une date écrite en dur.
    @Test func datesFollowTheClock() async throws {
        let later = FixedClock(instant: evening.now().addingTimeInterval(40 * 86_400))
        let laterEnvironment = AppEnvironment.guestTour(clock: later, timeZone: paris)
        let laterToday = LocalDate(later.now(), in: paris)
        let day = try await laterEnvironment.dayRepository.day(laterToday)
        #expect(day.meals.count == 4)
        #expect(day.meals.allSatisfy { $0.eatenOn == laterToday })
        let sessions = try await laterEnvironment.activityRepository.activities(ActivityQuery(per: 100)).items
        #expect(sessions.contains { $0.performedOn == laterToday })
        #expect(sessions.allSatisfy { $0.performedAt <= later.now() })
    }

    // Une écriture qui passerait la règle est refusée par le dépôt, sans rien changer.
    @Test func sampleRepositoriesRefuseWritesWithoutKeepingAnything() async throws {
        let before = try await environment.dayRepository.day(today)
        await #expect(throws: AppError.actionDenied) {
            _ = try await environment.mealRepository.createMeal(
                MealDraft(mealType: .snack, eatenOn: today, lines: []),
                origin: .manual
            )
        }
        await #expect(throws: AppError.actionDenied) {
            try await environment.mealRepository.deleteMeal(id: before.meals[0].id)
        }
        await #expect(throws: AppError.actionDenied) {
            _ = try await environment.weighInRepository.createWeighIn(day: today, weightKg: 70, healthUUID: nil, replaceExisting: true)
        }
        await #expect(throws: AppError.actionDenied) {
            _ = try await environment.calorieGoalRepository.saveManualGoal(kcal: 2000)
        }
        #expect(try await environment.dayRepository.day(today) == before)
    }
}

// La règle unique des écritures et l'entrée, puis la sortie, de la visite.
@MainActor
struct GuestTourSessionTests {
    private func makeSession(state: SessionState = .signedOut(.welcome)) -> (SessionStore, InMemoryTokenStore, FakeProfileRepository) {
        let tokenStore = InMemoryTokenStore()
        let profiles = FakeProfileRepository(result: .success(.sample))
        let session = SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: profiles,
            initialState: state
        )
        return (session, tokenStore, profiles)
    }

    private func makeTour(_ session: SessionStore) -> GuestTour {
        GuestTour(session: session, environment: .guestTour(clock: evening, timeZone: paris))
    }

    @Test func writeDuringTheTourOpensTheInvitationInsteadOfWriting() {
        let (session, _, _) = makeSession(state: .guestTour)
        let tour = makeTour(session)
        var wrote = false
        WriteAccess(tour: tour).perform { wrote = true }
        #expect(!wrote)
        #expect(tour.isInvitationPresented)
        #expect(session.state == .guestTour, "L'invitation ne fait pas quitter la visite.")
    }

    @Test func writeOutsideTheTourRuns() {
        var wrote = false
        WriteAccess.granted.perform { wrote = true }
        #expect(wrote)
        #expect(!WriteAccess.granted.isGuestTour)
    }

    @Test func laterClosesTheInvitationAndKeepsTheTour() {
        let (session, _, _) = makeSession(state: .guestTour)
        let tour = makeTour(session)
        tour.inviteToSignUp()
        tour.dismissInvitation()
        #expect(!tour.isInvitationPresented)
        #expect(session.state == .guestTour)
    }

    @Test func discoverFromWelcomeStartsTheTourWithoutCallingTheAPI() throws {
        let (session, tokenStore, profiles) = makeSession()
        session.startGuestTour()
        #expect(session.state == .guestTour)
        #expect(try tokenStore.readToken() == nil)
        #expect(profiles.fetchCallCount == 0)
    }

    @Test func tourStartsOnlyWithoutSession() {
        let (session, _, _) = makeSession(state: .signedIn(.sample))
        session.startGuestTour()
        #expect(session.state == .signedIn(.sample))
    }

    @Test func leavingTheTourGoesBackToWelcomeWithoutToken() throws {
        let (session, tokenStore, _) = makeSession(state: .guestTour)
        let tour = makeTour(session)
        let generation = session.generation
        WriteAccess(tour: tour).leaveTour()
        #expect(session.state == .signedOut(.welcome))
        #expect(try tokenStore.readToken() == nil)
        #expect(session.generation != generation, "Un résultat de la visite arrivé après la sortie est ignoré.")
    }

    @Test func createAccountFromTheInvitationOpensSignUp() throws {
        let (session, tokenStore, _) = makeSession(state: .guestTour)
        let tour = makeTour(session)
        tour.inviteToSignUp()
        tour.createAccount()
        #expect(session.state == .signedOut(.signUp))
        #expect(!tour.isInvitationPresented)
        #expect(try tokenStore.readToken() == nil)
    }

    // Retour au premier plan pendant la visite : la session de l'app ne relit pas le profil (pas d'API).
    @Test func refreshDuringTheTourCallsNothing() async {
        let (session, _, profiles) = makeSession(state: .guestTour)
        await session.refresh()
        #expect(profiles.fetchCallCount == 0)
        #expect(session.state == .guestTour)
        #expect(!session.handle(.unauthorized, from: session.generation))
    }
}
