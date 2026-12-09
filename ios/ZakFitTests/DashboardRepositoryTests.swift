import Foundation
import Testing
@testable import ZakFit

struct DashboardRepositoryTests {
    private func repository(_ api: StubAPI) -> APIDashboardRepository {
        APIDashboardRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
    }

    @Test func requestsTheDashboardOfTodayWithoutDate() async throws {
        let api = StubAPI(status: 200, json: DashboardFixtures.morning)
        _ = try await repository(api).dashboard(on: nil)
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "http://\(api.host)/appios/dashboard")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt")
    }

    @Test func requestsAGivenDay() async throws {
        let api = StubAPI(status: 200, json: DashboardFixtures.morning)
        _ = try await repository(api).dashboard(on: LocalDate("2026-12-02")!)
        #expect(api.requests.first?.url?.absoluteString == "http://\(api.host)/appios/dashboard?date=2026-12-02")
    }

    @Test func decodesTheMorningOracleExactly() async throws {
        let api = StubAPI(status: 200, json: DashboardFixtures.morning)
        let dashboard = try await repository(api).dashboard(on: nil)
        #expect(api.requests.count == 1)
        #expect(dashboard.date == LocalDate("2026-12-02")!)
        #expect(dashboard.consumed == NutritionTotals(
            kcal: 756, proteinG: Decimal(string: "62.77")!, carbsG: Decimal(string: "66.46")!, fatG: Decimal(string: "26.05")!
        ))
        #expect(dashboard.mealsCount == 2)
        #expect(dashboard.calorieTarget?.kcal == 2640)
        #expect(dashboard.balanceKcal == -1884)
        #expect(dashboard.macros.map(\.macro) == [.protein, .carbs, .fat])
        #expect(dashboard.macros.map(\.percent) == [Decimal(string: "63.4")!, 21, Decimal(string: "23.9")!])
        #expect(dashboard.burned == DashboardBurned(kcal: 389, sessions: 2, minutes: 50, incomplete: false))
        #expect(dashboard.activeEnergyKcal == 620)
        #expect(dashboard.weekMinutes == 95)
        #expect(dashboard.activityGoals == [DashboardActivityGoal(
            id: DashboardFixtures.goalID, metric: .minutes, period: .week, categoryID: DashboardFixtures.cardioID,
            targetValue: 150, periodStart: LocalDate("2026-11-30")!, periodEnd: LocalDate("2026-12-06")!,
            achievedValue: 75, percent: 50, reached: false
        )])
        #expect(dashboard.alerts.isEmpty)
        #expect(dashboard.recommendations == [.activitySuggestion(
            goalID: DashboardFixtures.goalID, typeID: DashboardFixtures.runningID, minutes: 75, kcal: Decimal(string: "726.25")!
        )])
    }

    @Test func decodesEveningAlertsThenAdvice() async throws {
        let api = StubAPI(status: 200, json: DashboardFixtures.evening)
        let dashboard = try await repository(api).dashboard(on: nil)
        #expect(api.requests.count == 1)
        #expect(dashboard.alerts == [
            .macroLow(.protein, percent: Decimal(string: "63.4")!),
            .macroLow(.carbs, percent: 21),
            .macroLow(.fat, percent: Decimal(string: "23.9")!),
        ])
        #expect(dashboard.recommendations.prefix(3) == [
            .macroMissing(.protein, missingG: Decimal(string: "36.23")!),
            .macroMissing(.carbs, missingG: Decimal(string: "250.54")!),
            .macroMissing(.fat, missingG: Decimal(string: "82.95")!),
        ])
        #expect(dashboard.recommendations.count == 4)
    }

    @Test func decodesTheExcessAfterDinner() async throws {
        let api = StubAPI(status: 200, json: DashboardFixtures.afterDinner)
        let dashboard = try await repository(api).dashboard(on: nil)
        #expect(api.requests.count == 1)
        #expect(dashboard.balanceKcal == 116)
        #expect(dashboard.alerts == [
            .calorieGoalExceeded(percent: Decimal(string: "104.4")!, excessKcal: 116),
            .macroHigh(.fat, percent: Decimal(string: "115.6")!),
        ])
        #expect(dashboard.burned.incomplete)
        #expect(dashboard.activeEnergyKcal == nil)
    }

    @Test func decodesAnEmptyAccount() async throws {
        let api = StubAPI(status: 200, json: DashboardFixtures.empty)
        let dashboard = try await repository(api).dashboard(on: nil)
        #expect(api.requests.count == 1)
        #expect(dashboard.calorieTarget == nil)
        #expect(dashboard.balanceKcal == nil)
        #expect(dashboard.macros.isEmpty && dashboard.alerts.isEmpty && dashboard.recommendations.isEmpty)
        #expect(dashboard.activityGoals.isEmpty)
        #expect(dashboard.consumed == .zero)
    }

    @Test func ignoresUnknownCodesWithoutFailing() async throws {
        let api = StubAPI(status: 200, json: DashboardFixtures.unknownCodes)
        let dashboard = try await repository(api).dashboard(on: nil)
        #expect(api.requests.count == 1)
        #expect(dashboard.macros.isEmpty)
        #expect(dashboard.alerts.isEmpty)
        #expect(dashboard.recommendations.isEmpty)
    }

    @Test func mapsAnExpiredSession() async throws {
        let api = StubAPI(status: 401, json: Fixtures.errorJSON("Unauthorized"))
        await #expect(throws: AppError.unauthorized) {
            _ = try await repository(api).dashboard(on: nil)
        }
    }
}
