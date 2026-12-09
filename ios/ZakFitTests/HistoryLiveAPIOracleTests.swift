import Foundation
import Testing
@testable import ZakFit

// Oracles du lot H sur la vraie API locale : chaque chiffre des écrans Historique et Day detail
// (ViewModels branchés sur APIHistoryRepository) est comparé au JSON brut de la même route.
// Lancé seulement à la demande : TEST_RUNNER_ZAKFIT_HISTORY_ORACLE_SECRETS=<fichier JSON du compte jetable>.
// Le fichier (hors dépôt) donne le jeton ; le test n'affiche jamais ni jeton ni mot de passe.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ZAKFIT_HISTORY_ORACLE_SECRETS"] != nil), .serialized)
struct HistoryLiveAPIOracleTests {
    private static let baseURL = URL(string: "http://127.0.0.1:8090")!
    private let zone = TimeZone(identifier: "Europe/Paris")!

    private struct Account: Decodable {
        let token: String
    }

    private func token() throws -> String {
        let path = try #require(ProcessInfo.processInfo.environment["ZAKFIT_HISTORY_ORACLE_SECRETS"])
        let accounts = try JSONDecoder().decode([String: Account].self, from: Data(contentsOf: URL(filePath: path)))
        return try #require(accounts["main"]?.token)
    }

    private func record(_ lines: [String]) throws {
        let path = try #require(ProcessInfo.processInfo.environment["ZAKFIT_HISTORY_ORACLE_SECRETS"])
        let output = URL(filePath: path).deletingLastPathComponent().appending(path: "lotH-oracles-live.txt")
        let previous = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        try (previous + lines.joined(separator: "\n") + "\n").write(to: output, atomically: true, encoding: .utf8)
    }

    // JSON brut de la route, sans passer par les DTO de l'app.
    private func raw(_ path: String) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: Self.baseURL.absoluteString + path)!)
        request.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    private func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    // Decimal de l'app face au nombre JSON brut (Double) : égaux au millionième près (arrondi binaire du Double).
    private func same(_ value: Decimal, _ raw: Any?) -> Bool {
        guard let raw = number(raw) else { return false }
        return abs(double(value) - raw) < 0.000_001
    }

    private func repository() throws -> APIHistoryRepository {
        APIHistoryRepository(client: APIClient(baseURL: Self.baseURL, tokenStore: InMemoryTokenStore(token: try token())))
    }

    // Compare chaque jour de la vue aux périodes brutes, puis la moyenne et les jours dans l'objectif recalculés à part.
    private func check(_ viewModel: HistoryViewModel, label: String) async throws -> [String] {
        let window = viewModel.window
        let json = try await raw("/appios/history?from=\(window.from)&to=\(window.to)&groupBy=\(window.groupBy.rawValue)")
        let periods = try #require(json["periods"] as? [[String: Any]])
        let summary = try #require(viewModel.summary)
        #expect(summary.periods.count == periods.count)
        var lines = ["\(label) \(window.from)→\(window.to) groupBy=\(window.groupBy.rawValue) : \(periods.count) périodes"]
        let today = viewModel.today
        var finished: [(kcal: Double, target: Double?)] = []
        for (period, rawPeriod) in zip(summary.periods, periods) {
            let consumed = try #require((rawPeriod["consumed"] as? [String: Any])?["kcal"])
            #expect(same(period.consumed.kcal, consumed))
            #expect(same(period.burnedKcal, rawPeriod["burnedKcal"]))
            #expect(period.burnedIncomplete == (rawPeriod["burnedIncomplete"] as? Bool))
            #expect(period.activityMinutes == (rawPeriod["activityMinutes"] as? Int))
            #expect(period.mealsCount == (rawPeriod["mealsCount"] as? Int))
            #expect(period.targetKcal == (rawPeriod["targetKcal"] as? Int))
            #expect(period.start?.description == rawPeriod["periodStart"] as? String)
            if let start = LocalDate(rawPeriod["periodStart"] as? String ?? ""), start < today,
               (rawPeriod["mealsCount"] as? Int ?? 0) > 0 {
                finished.append((number(consumed) ?? 0, number(rawPeriod["targetKcal"])))
            }
            if (rawPeriod["mealsCount"] as? Int ?? 0) > 0 || (rawPeriod["sessions"] as? Int ?? 0) > 0 {
                lines.append("  \(rawPeriod["periodStart"] ?? "") : JSON consumed \(consumed) burned \(rawPeriod["burnedKcal"] ?? "") target \(rawPeriod["targetKcal"] ?? "null") min \(rawPeriod["activityMinutes"] ?? "") — app \(NutritionFormat.kcal(period.consumed.kcal)) kcal · \(period.activityMinutes) min")
            }
        }
        let totals = try #require(json["totals"] as? [String: Any])
        #expect(same(summary.totals.burnedKcal, totals["burnedKcal"]))
        #expect(summary.totals.sessions == totals["sessions"] as? Int)
        #expect(summary.totals.activityMinutes == totals["activityMinutes"] as? Int)
        #expect(totals["periodStart"] == nil)
        if window.groupBy == .day {
            let expectedAverage = finished.isEmpty ? nil : (finished.map(\.kcal).reduce(0, +) / Double(finished.count)).rounded()
            #expect(viewModel.average.map { double($0.rounded(scale: 0)) } == expectedAverage)
            let withTarget = finished.filter { $0.target != nil }
            let inGoal = withTarget.filter { $0.kcal * 100 >= $0.target! * 90 && $0.kcal * 100 <= $0.target! * 110 }
            #expect(viewModel.goalDays.withTarget == withTarget.count)
            #expect(viewModel.goalDays.inGoal == inGoal.count)
            lines.append("  moyenne app \(viewModel.average.map(NutritionFormat.kcal) ?? "–") / attendue \(expectedAverage.map { String(Int($0)) } ?? "–") ; objectif app \(viewModel.goalDays.inGoal)/\(viewModel.goalDays.withTarget) / attendu \(inGoal.count)/\(withTarget.count)")
        }
        lines.append("  totaux JSON burned \(totals["burnedKcal"] ?? "") sessions \(totals["sessions"] ?? "") min \(totals["activityMinutes"] ?? "") incomplete \(totals["burnedIncomplete"] ?? "")")
        return lines
    }

    @Test func historyScreensMatchTheAPI() async throws {
        let session = MealScreenSupport.session(timeZone: "Europe/Paris")
        let viewModel = HistoryViewModel(repository: try repository(), clock: SystemClock(), session: session)
        let today = viewModel.today
        var lines = ["# Lot H, vraie API, \(Date().formatted(.iso8601))"]

        await viewModel.load()
        lines += try await check(viewModel, label: "Semaine")

        viewModel.setScope(.month)
        await viewModel.load()
        #expect(viewModel.window.dayCount == today.lastOfMonth.day)
        lines += try await check(viewModel, label: "Mois")

        viewModel.showRange(from: today.adding(days: -2), to: today)
        await viewModel.load()
        lines += try await check(viewModel, label: "Plage")

        viewModel.showRange(from: today.adding(days: -99), to: today)
        await viewModel.load()
        #expect(viewModel.window.groupBy == .week)
        lines += try await check(viewModel, label: "Plage 100 jours")
        try record(lines)
    }

    @Test func dayDetailMatchesTheAPI() async throws {
        let session = MealScreenSupport.session(timeZone: "Europe/Paris")
        let today = LocalDate(Date(), in: zone)
        var lines: [String] = []
        for date in [today, today.adding(days: -1), today.adding(days: -2)] {
            let viewModel = DayDetailViewModel(
                date: date,
                repository: try repository(),
                activityRepository: UnavailableActivityCatalog(),
                clock: SystemClock(),
                session: session
            )
            await viewModel.load()
            let day = try #require(viewModel.day)
            let json = try await raw("/appios/history/days/\(date)")
            let consumed = try #require(json["consumed"] as? [String: Any])
            let burned = try #require(json["burned"] as? [String: Any])
            let meals = try #require(json["meals"] as? [[String: Any]])
            let activities = try #require(json["activities"] as? [[String: Any]])
            let target = (json["calorieTarget"] as? [String: Any])?["kcalTarget"] as? Int
            #expect(same(day.consumed.kcal, consumed["kcal"]))
            #expect(same(day.consumed.proteinG, consumed["proteinG"]))
            #expect(same(day.burned.kcal, burned["kcal"]))
            #expect(day.burned.incomplete == burned["incomplete"] as? Bool)
            #expect(day.meals.map(\.mealType.rawValue) == meals.compactMap { $0["mealType"] as? String })
            #expect(day.meals.map(\.lines.count) == meals.map { ($0["items"] as? [Any])?.count ?? -1 })
            #expect(day.activities.count == activities.count)
            #expect(day.calorieTarget?.kcal == target)
            #expect((day.weighIn == nil) == (json["weighIn"] is NSNull))
            #expect((day.activeEnergyKcal == nil) == (json["activeEnergyKcal"] is NSNull))
            let percent = viewModel.percentOfTarget.map(NutritionFormat.kcal) ?? "–"
            lines.append("Day detail \(date) : JSON consumed \(consumed["kcal"] ?? "") target \(target.map(String.init) ?? "null") burned \(burned["kcal"] ?? "") incomplete \(burned["incomplete"] ?? "") meals \(meals.count) activities \(activities.count) — app « \(NutritionFormat.kcal(day.consumed.kcal)) sur \(target.map(String.init) ?? "–") », \(percent) %, statut \(String(describing: viewModel.status))")
        }
        try record(lines)
    }
}

// Référentiel vide : le test ne regarde pas les illustrations des séances.
private struct UnavailableActivityCatalog: ActivityRepository {
    func categories() async throws -> [ActivityCategory] { [] }
    func activities(_ query: ActivityQuery) async throws -> Page<Activity> { throw AppError.server }
    func estimate(typeID: UUID, durationMin: Int) async throws -> ActivityEstimate { throw AppError.server }
    func createActivity(_ draft: ActivityDraft) async throws -> Activity { throw AppError.server }
    func updateActivity(id: UUID, _ changes: ActivityChanges) async throws -> Activity { throw AppError.server }
    func linkHealthWorkout(activityID: UUID, healthUUID: UUID) async throws -> Activity { throw AppError.server }
    func deleteActivity(id: UUID) async throws { throw AppError.server }
}
