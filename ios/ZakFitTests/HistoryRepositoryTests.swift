import Foundation
import Testing
@testable import ZakFit

// Oracles du lot H (recherche §1.4, `backend/Tests/ZakFitAPITests/DashboardTests.swift`) décodés par APIHistoryRepository.
struct HistoryRepositoryTests {
    private func repository(_ api: StubAPI) -> APIHistoryRepository {
        APIHistoryRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
    }

    @Test func weekSummaryOracleIsDecodedWithTotalsWithoutPeriodBounds() async throws {
        let api = StubAPI(status: 200, json: HistoryFixtures.weekSummaryJSON)
        let summary = try await repository(api).summary(
            from: LocalDate("2026-10-28")!, to: LocalDate("2026-11-24")!, groupBy: .week
        )

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "http://\(api.host)/appios/history?from=2026-10-28&to=2026-11-24&groupBy=week")
        #expect(summary.groupBy == .week)
        #expect(summary.periods.count == 5)
        #expect(summary.periods.map { $0.start?.description } == ["2026-10-28", "2026-11-02", "2026-11-09", "2026-11-16", "2026-11-23"])
        #expect(summary.periods.map { $0.end?.description } == ["2026-11-01", "2026-11-08", "2026-11-15", "2026-11-22", "2026-11-24"])
        #expect(summary.periods.map(\.targetKcal) == [nil, 2440, 2440, 5080, nil])
        #expect(summary.periods.map(\.consumed.kcal) == [1000, 2196, Decimal(string: "2195.99")!, Decimal(string: "5588.01")!, 0])
        #expect(summary.periods.map(\.mealsCount) == [1, 1, 2, 2, 0])
        #expect(summary.periods.map(\.daysLogged) == [1, 1, 1, 2, 0])
        #expect(summary.periods.map(\.daysWithTarget) == [0, 1, 1, 2, 0])
        #expect(summary.totals.start == nil && summary.totals.end == nil)
        #expect(summary.totals.mealsCount == 6)
    }

    @Test func dailySummaryGivesInAndOutOfGoalDays() async throws {
        let api = StubAPI(status: 200, json: HistoryFixtures.daySummaryJSON)
        let summary = try await repository(api).summary(
            from: LocalDate("2026-11-19")!, to: LocalDate("2026-11-21")!, groupBy: .day
        )
        #expect(api.requests.first?.url?.absoluteString == "http://\(api.host)/appios/history?from=2026-11-19&to=2026-11-21&groupBy=day")

        let entries = HistoryRules.entries(of: summary, today: LocalDate("2026-12-02")!)
        #expect(entries.map(\.date.description) == ["2026-11-19", "2026-11-20", "2026-11-21"])
        // 2 684 / 2 440 dans l'objectif, 0 sans cible exclu, 2 904,01 / 2 640 hors objectif (RG52 : chaque jour sa cible).
        let goal = HistoryRules.goalDays(entries)
        #expect(goal.inGoal == 1)
        #expect(goal.withTarget == 2)
        #expect(HistoryRules.targets(entries) == [2440, 2640])
    }

    @Test func dayDetailOracleIsDecoded() async throws {
        let api = StubAPI(status: 200, json: HistoryFixtures.dayDetailJSON(weighIn: nil, activeEnergy: nil))
        let day = try await repository(api).day(LocalDate("2026-11-21")!)

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "http://\(api.host)/appios/history/days/2026-11-21")
        #expect(day.date == LocalDate("2026-11-21"))
        #expect(day.meals.map(\.mealType) == [.breakfast, .dinner])
        #expect(day.consumed == NutritionTotals(kcal: Decimal(string: "1400.50")!, proteinG: 20, carbsG: 80, fatG: 0))
        // 1 400,50 → « 1 401 kcal » (arrondi .plain, comme l'API).
        #expect(NutritionFormat.kcal(day.consumed.kcal) == Decimal(1401).formatted(.number.precision(.fractionLength(0))))
        #expect(day.burned == BurnedSummary(kcal: 291, sessions: 2, minutes: 50, incomplete: true))
        #expect(day.activities.map(\.durationMin) == [30, 20])
        #expect(day.activities.map(\.kcalStatus) == [.entered, .unknown])
        #expect(day.calorieTarget?.kcal == 2640)
        #expect(day.calorieTarget?.effectiveFrom == LocalDate("2026-11-20"))
        #expect(day.weighIn == nil)
        #expect(day.activeEnergyKcal == nil)
        #expect(!day.isEmpty)
    }

    @Test func dayDetailWithConsentHasWeighInAndActiveEnergy() async throws {
        let api = StubAPI(status: 200, json: HistoryFixtures.dayDetailJSON(
            weighIn: HistoryFixtures.weighInJSON, activeEnergy: "620"
        ))
        let day = try await repository(api).day(LocalDate("2026-11-21")!)
        #expect(day.weighIn?.weightKg == 80)
        #expect(day.weighIn?.weighedOn == LocalDate("2026-11-21"))
        #expect(day.activeEnergyKcal == 620)
    }

    @Test func emptyDayWithoutTargetIsDecoded() async throws {
        let api = StubAPI(status: 200, json: HistoryFixtures.emptyDayJSON)
        let day = try await repository(api).day(LocalDate("2026-10-15")!)
        #expect(day.isEmpty)
        #expect(day.consumed == .zero)
        #expect(day.burned == .zero)
        #expect(day.calorieTarget == nil)
    }

    @Test func futureDayAnswersValidation() async throws {
        let api = StubAPI(status: 400, json: Fixtures.errorJSON("Le jour demandé ne peut pas être dans le futur."))
        await #expect(throws: AppError.self) {
            _ = try await repository(api).day(LocalDate("2026-12-31")!)
        }
    }
}

// Réponses JSON de /appios/history, au format de Vapor (clés de `totals` sans bornes, nombres sans décimale possible).
enum HistoryFixtures {
    static func period(
        _ start: String?, _ end: String?, kcal: String, meals: Int, logged: Int, target: Int?, withTarget: Int,
        burned: String = "0", incomplete: Bool = false, sessions: Int = 0, minutes: Int = 0
    ) -> String {
        var bounds = ""
        if let start, let end { bounds = #""periodStart":"\#(start)","periodEnd":"\#(end)","# }
        return """
        {\(bounds)"consumed":{"kcal":\(kcal),"proteinG":0,"carbsG":0,"fatG":0},"burnedKcal":\(burned),\
        "burnedIncomplete":\(incomplete),"sessions":\(sessions),"activityMinutes":\(minutes),"mealsCount":\(meals),\
        "daysLogged":\(logged),"targetKcal":\(target.map(String.init) ?? "null"),"daysWithTarget":\(withTarget)}
        """
    }

    static let weekSummaryJSON = """
    {"from":"2026-10-28","to":"2026-11-24","groupBy":"week","periods":[\
    \(period("2026-10-28", "2026-11-01", kcal: "1000", meals: 1, logged: 1, target: nil, withTarget: 0)),\
    \(period("2026-11-02", "2026-11-08", kcal: "2196", meals: 1, logged: 1, target: 2440, withTarget: 1)),\
    \(period("2026-11-09", "2026-11-15", kcal: "2195.99", meals: 2, logged: 1, target: 2440, withTarget: 1)),\
    \(period("2026-11-16", "2026-11-22", kcal: "5588.01", meals: 2, logged: 2, target: 5080, withTarget: 2)),\
    \(period("2026-11-23", "2026-11-24", kcal: "0", meals: 0, logged: 0, target: nil, withTarget: 0))],\
    "totals":\(period(nil, nil, kcal: "10980", meals: 6, logged: 5, target: 9960, withTarget: 4))}
    """

    static let daySummaryJSON = """
    {"from":"2026-11-19","to":"2026-11-21","groupBy":"day","periods":[\
    \(period("2026-11-19", "2026-11-19", kcal: "2684", meals: 1, logged: 1, target: 2440, withTarget: 1)),\
    \(period("2026-11-20", "2026-11-20", kcal: "0", meals: 0, logged: 0, target: nil, withTarget: 0)),\
    \(period("2026-11-21", "2026-11-21", kcal: "2904.01", meals: 1, logged: 1, target: 2640, withTarget: 1, burned: "291", incomplete: true, sessions: 2, minutes: 50))],\
    "totals":\(period(nil, nil, kcal: "5588.01", meals: 2, logged: 2, target: 5080, withTarget: 2, burned: "291", incomplete: true, sessions: 2, minutes: 50))}
    """

    static func meal(id: String, type: String, kcal: String, protein: String, carbs: String) -> String {
        """
        {"id":"\(id)","mealType":"\(type)","eatenOn":"2026-11-21","origin":"manual","items":[\
        {"id":"1a2b3c4d-5e6f-4a1b-8c2d-\(id.suffix(12))","foodID":"f00d0000-0000-4000-8000-000000032140","ciqualCode":"32140",\
        "foodNameFr":"Flocons d'avoine","foodNameEn":"Oat flakes","foodIsArchived":false,"quantityG":100,\
        "foodPortionID":null,"portionLabelFr":null,"portionLabelEn":null,"portionCount":null,\
        "kcal":\(kcal),"proteinG":\(protein),"carbsG":\(carbs),"fatG":0,"estimatedG":null}],\
        "totals":{"kcal":\(kcal),"proteinG":\(protein),"carbsG":\(carbs),"fatG":0},\
        "createdAt":"2026-11-21T07:10:00Z","updatedAt":"2026-11-21T07:10:00.123Z"}
        """
    }

    static func activity(id: String, at: String, minutes: Int, kcal: String?, status: String) -> String {
        """
        {"id":"\(id)","performedAt":"\(at)","performedOn":"2026-11-21","durationMin":\(minutes),\
        "kcal":\(kcal ?? "null"),"kcalStatus":"\(status)","source":"manual","healthUUID":null,\
        "activityTypeID":"b2000000-0000-4000-8000-000000000001","activityTypeNameFr":"Course","activityTypeNameEn":"Running",\
        "activityCategoryID":"a1000000-0000-4000-8000-000000000001","activityCategoryCode":"cardio"}
        """
    }

    static let weighInJSON = """
    {"id":"c0ffee00-0000-4000-8000-000000000001","weighedOn":"2026-11-21","weightKg":80,"source":"manual",\
    "healthUUID":null,"createdAt":"2026-11-21T07:00:00Z"}
    """

    static func dayDetailJSON(weighIn: String?, activeEnergy: String?) -> String {
        """
        {"date":"2026-11-21","meals":[\
        \(meal(id: "6d1f3c2a-8b4e-4f1a-9c7d-000000000001", type: "breakfast", kcal: "500.00", protein: "20.00", carbs: "0")),\
        \(meal(id: "6d1f3c2a-8b4e-4f1a-9c7d-000000000002", type: "dinner", kcal: "900.50", protein: "0", carbs: "80.00"))],\
        "consumed":{"kcal":1400.50,"proteinG":20.00,"carbsG":80.00,"fatG":0},\
        "activities":[\
        \(activity(id: "ac000000-0000-4000-8000-000000000001", at: "2026-11-21T08:00:00Z", minutes: 30, kcal: "291", status: "entered")),\
        \(activity(id: "ac000000-0000-4000-8000-000000000002", at: "2026-11-21T18:00:00Z", minutes: 20, kcal: nil, status: "unknown"))],\
        "burned":{"kcal":291,"sessions":2,"minutes":50,"incomplete":true},\
        "activeEnergyKcal":\(activeEnergy ?? "null"),\
        "calorieTarget":{"kcalTarget":2640,"proteinGTarget":99,"carbsGTarget":317,"fatGTarget":109,"mode":"manual","effectiveFrom":"2026-11-20"},\
        "weighIn":\(weighIn ?? "null")}
        """
    }

    static let emptyDayJSON = """
    {"date":"2026-10-15","meals":[],"consumed":{"kcal":0,"proteinG":0,"carbsG":0,"fatG":0},"activities":[],\
    "burned":{"kcal":0,"sessions":0,"minutes":0,"incomplete":false},"activeEnergyKcal":null,"calorieTarget":null,"weighIn":null}
    """
}
