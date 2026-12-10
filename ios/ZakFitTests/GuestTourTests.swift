import Foundation
import Testing
@testable import ZakFit

// Visite sans compte (cas « Découvrir l'app ») : données d'exemple qui concordent, Services qui ne parlent pas
// à l'API et refusent les écritures, entrée et sortie de la visite sans jeton.

// Mercredi 9 décembre 2026, 19 h 30 à Paris : le soir, pour que le tableau de bord calcule aussi ses conseils.
private let paris = TimeZone(identifier: "Europe/Paris")!
private let evening = Date(timeIntervalSince1970: 1_796_841_000)

// Les chiffres d'Aujourd'hui, de Repas, d'Objectifs et de l'Historique viennent des mêmes données d'exemple.
struct SampleDataConsistencyTests {
    private let sample = SampleData(now: evening, timeZone: paris)
    private var today: LocalDate { sample.today }

    @Test func todayTotalIsTheSumOfTodaysSampleMeals() throws {
        let dashboard = try sample.dashboard(on: nil)
        let mealDay = sample.mealDay(on: today)
        let historyDay = try sample.historyDay(today)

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

    @Test func calorieTargetIsTheSameEverywhere() throws {
        let goal = sample.calorieGoal
        let dashboard = try sample.dashboard(on: nil)
        let historyDay = try sample.historyDay(today)
        let week = try sample.historySummary(from: today.adding(days: -6), to: today, groupBy: .day)

        #expect(goal.effectiveKcal == SampleData.targetKcal)
        #expect(dashboard.calorieTarget?.kcal == goal.effectiveKcal)
        #expect(sample.mealDay(on: today).calorieTarget?.kcal == goal.effectiveKcal)
        #expect(historyDay.calorieTarget?.kcal == goal.effectiveKcal)
        #expect(week.periods.allSatisfy { $0.targetKcal == goal.effectiveKcal })
        #expect(dashboard.macros.map(\.targetG) == [goal.proteinG, goal.carbsG, goal.fatG])
    }

    // Une semaine d'historique : chaque jour reprend les repas de l'écran Repas, le total en est la somme.
    @Test func weekOfHistoryMatchesTheMealsOfEachDay() throws {
        let week = try sample.historySummary(from: today.adding(days: -6), to: today, groupBy: .day)
        #expect(week.periods.count == 7)
        var total = NutritionTotals.zero
        for period in week.periods {
            let date = try #require(period.start)
            let mealDay = sample.mealDay(on: date)
            #expect(period.consumed == mealDay.consumed, "Jour \(date)")
            #expect(period.mealsCount == 4)
            total = total + mealDay.consumed
        }
        #expect(week.totals.consumed == total)
        #expect(week.totals.daysLogged == 7)
        #expect(week.totals.targetKcal == SampleData.targetKcal * 7)
        // Avant la semaine d'exemple, rien.
        #expect(try sample.historyDay(today.adding(days: -7)).isEmpty)
    }

    // Deux séances, deux objectifs d'activité, une pesée ; même progression sur Aujourd'hui et Objectifs.
    @Test func activityGoalsShowTheSameProgressOnTodayAndGoals() throws {
        let dashboard = try sample.dashboard(on: nil)
        let sessions = sample.activityPage(ActivityQuery(per: 100)).items

        #expect(sessions.count == 2)
        #expect(sample.activityGoals.count == 2)
        #expect(sample.weighIns.count == 1)
        for line in dashboard.activityGoals {
            let goalProgress = try #require(sample.activityGoalProgress.first { $0.goalID == line.id })
            #expect(goalProgress.achieved == line.achievedValue)
            #expect(goalProgress.percent == line.percent)
        }
        // Les kcal brûlées du jour sont celles des séances du jour.
        let todaySessions = sessions.filter { $0.performedOn == today }
        #expect(dashboard.burned.kcal == todaySessions.compactMap(\.kcal).reduce(0, +))
        #expect(dashboard.burned.sessions == todaySessions.count)
    }

    // Les dates suivent l'instant donné : un autre jour, d'autres dates, jamais une date écrite en dur.
    @Test func datesFollowTheClock() {
        let later = SampleData(now: evening.addingTimeInterval(40 * 86_400), timeZone: paris)
        let day = later.mealDay(on: later.today)
        #expect(day.meals.count == 4)
        #expect(day.meals.allSatisfy { $0.eatenOn == later.today })
        let sessions = later.activityPage(ActivityQuery(per: 100)).items
        #expect(sessions.contains { $0.performedOn == later.today })
        #expect(sessions.allSatisfy { $0.performedAt <= later.now })
    }

    @Test func futureDayIsRefusedLikeTheAPI() {
        #expect(throws: AppError.validation(reason: SampleData.futureDayReason)) {
            _ = try sample.historyDay(today.adding(days: 1))
        }
    }
}

// Pendant la visite, chaque Service lit les données d'exemple et refuse toute écriture, sans appeler l'API.
@MainActor
struct GuestServicesTests {
    // L'API simulée note chaque requête : la visite ne doit en envoyer aucune.
    private let api = StubAPI(status: 500, json: "{}")

    private func guestSession() -> SessionStore {
        let session = SessionStore(service: AuthService(apiClient: api.client(), keychain: .preview), keychain: .preview)
        session.startGuestTour()
        return session
    }

    @Test func readsComeFromTheSampleDataWithoutRequest() async throws {
        let session = guestSession()
        let meals = MealService(apiClient: api.client(), sessionStore: session)
        let dashboard = DashboardService(apiClient: api.client(), sessionStore: session)
        let goals = CalorieGoalService(apiClient: api.client(), sessionStore: session)

        let today = SampleData.current.today
        #expect(try await meals.day(today).meals.count == 4)
        #expect(try await dashboard.dashboard(on: nil).mealsCount == 4)
        #expect(try await goals.fetchCalorieGoal()?.effectiveKcal == SampleData.targetKcal)
        #expect(api.requests.isEmpty)
    }

    @Test func writesAreRefusedWithoutRequest() async {
        let session = guestSession()
        let meals = MealService(apiClient: api.client(), sessionStore: session)
        let weighIns = WeighInService(apiClient: api.client(), sessionStore: session)
        let today = SampleData.current.today

        await #expect(throws: AppError.actionDenied) {
            _ = try await meals.createMeal(MealDraft(mealType: .snack, eatenOn: today, lines: []), origin: .manual)
        }
        await #expect(throws: AppError.actionDenied) {
            _ = try await weighIns.createWeighIn(day: today, weightKg: 70, healthUUID: nil, replaceExisting: true)
        }
        #expect(api.requests.isEmpty)
    }

    // Sans session (aperçus SwiftUI), un Service se comporte comme pendant la visite.
    @Test func serviceWithoutSessionStaysOnTheSampleData() async throws {
        let history = HistoryService(apiClient: api.client())
        let today = SampleData.current.today
        #expect(try await history.day(today).meals.count == 4)
        #expect(api.requests.isEmpty)
    }
}

// Entrée et sortie de la visite : le jeton n'est ni lu ni écrit.
@MainActor
struct GuestTourSessionTests {
    private let keychain = KeychainService(service: "com.zakfit.tests.\(UUID().uuidString)")
    private let api = StubAPI(status: 500, json: "{}")

    private func makeSession() -> SessionStore {
        SessionStore(service: AuthService(apiClient: api.client(keychain: keychain), keychain: keychain), keychain: keychain)
    }

    @Test func discoverFromWelcomeStartsTheTourWithoutCallingTheAPI() throws {
        let session = makeSession()
        session.startGuestTour()
        #expect(session.isGuest)
        #expect(!session.isLoggedIn, "La visite n'est pas un compte.")
        #expect(session.user != nil, "Les onglets lisent le profil d'exemple.")
        #expect(try keychain.readToken() == nil)
        #expect(api.requests.isEmpty)
    }

    @Test func leavingTheTourGoesBackToWelcomeWithoutToken() throws {
        let session = makeSession()
        session.startGuestTour()
        session.leaveGuestTour()
        #expect(!session.isGuest)
        #expect(!session.isLoggedIn)
        #expect(session.authEntry == .welcome)
        #expect(try keychain.readToken() == nil)
        #expect(session.user == nil)
    }

    // Une écriture demandée par un écran : refusée pendant la visite, avec l'alerte « Créer un compte ».
    @Test func writingDuringTheTourOpensTheSignUpAlert() {
        let session = makeSession()
        session.startGuestTour()
        #expect(!session.canWrite())
        #expect(session.showSignUpAlert)
        #expect(api.requests.isEmpty)
    }

    @Test func createAccountFromTheAlertOpensSignUp() {
        let session = makeSession()
        session.startGuestTour()
        #expect(!session.canWrite())
        session.leaveGuestTour(toSignUp: true)
        #expect(session.authEntry == .signUp)
        #expect(!session.showSignUpAlert)
    }

    // Retour au premier plan pendant la visite : rien n'est relu, et une erreur ne ferme rien.
    @Test func refreshDuringTheTourCallsNothing() async {
        let session = makeSession()
        session.startGuestTour()
        await session.refresh()
        #expect(api.requests.isEmpty)
        #expect(session.isGuest)
        #expect(!session.handle(.unauthorized))
    }
}
