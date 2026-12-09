import Foundation
import Testing
@testable import ZakFit

// Règles de l'écran Historique : 90-110 % (AF:230), jours terminés (U3), périodes (RG38, D4, U5).
struct HistoryRulesTests {
    private func day(_ text: String) -> LocalDate { LocalDate(text)! }

    @Test(arguments: [("2196.00", true), ("2684.00", true), ("2195.99", false), ("2684.01", false), ("2440", true), ("0", false)])
    func goalRuleKeepsBoundsWithoutRounding(consumed: String, inGoal: Bool) {
        #expect(HistoryRules.isInGoal(consumedKcal: Decimal(string: consumed)!, targetKcal: 2440) == inGoal)
    }

    // Libellé de semaine au format de chaque langue (relecture m4).
    @Test func weekTitleFollowsTheLanguage() {
        let paris = TimeZone(identifier: "Europe/Paris")!
        let today = day("2026-12-09")
        let fr = HistoryFormat.weekTitle(from: day("2026-12-07"), to: day("2026-12-13"), today: today, timeZone: paris, locale: Locale(identifier: "fr_FR"))
        let en = HistoryFormat.weekTitle(from: day("2026-12-07"), to: day("2026-12-13"), today: today, timeZone: paris, locale: Locale(identifier: "en_US"))
        let across = HistoryFormat.weekTitle(from: day("2026-11-30"), to: day("2026-12-06"), today: today, timeZone: paris, locale: Locale(identifier: "fr_FR"))
        #expect(fr.contains("7") && fr.contains("13 décembre") && !fr.contains("2026"))
        #expect(en.hasPrefix("December 7") && en.contains("13"))
        #expect(across.contains("30 novembre") && across.contains("6 décembre"))
    }

    // Semaine de Figma (24 – 30 novembre, aujourd'hui jeudi 27) : 2 290, 2 520, 2 380, puis 1 240 en cours.
    private func figmaWeek(today: LocalDate = LocalDate("2026-11-27")!) -> [HistoryDayEntry] {
        let consumed: [Decimal] = [2290, 2520, 2380, 1240, 0, 0, 0]
        let summary = HistorySummary(
            from: day("2026-11-24"),
            to: day("2026-11-30"),
            groupBy: .day,
            periods: consumed.enumerated().map { index, kcal in
                let date = day("2026-11-24").adding(days: index)
                return HistoryPeriod(
                    start: date, end: date, consumed: NutritionTotals(kcal: kcal, proteinG: 0, carbsG: 0, fatG: 0),
                    burnedKcal: index == 1 ? 180 : 0, burnedIncomplete: false, sessions: index == 1 ? 1 : 0,
                    activityMinutes: index == 1 ? 50 : 0, mealsCount: kcal > 0 ? 3 : 0, daysLogged: kcal > 0 ? 1 : 0,
                    targetKcal: kcal > 0 ? 2440 : nil, daysWithTarget: kcal > 0 ? 1 : 0
                )
            },
            totals: HistoryPeriod(
                start: nil, end: nil, consumed: .zero, burnedKcal: 180, burnedIncomplete: false, sessions: 1,
                activityMinutes: 50, mealsCount: 12, daysLogged: 4, targetKcal: 9760, daysWithTarget: 4
            )
        )
        return HistoryRules.entries(of: summary, today: today)
    }

    @Test func averageCountsFinishedDaysOnly() throws {
        let entries = figmaWeek()
        let average = try #require(HistoryRules.average(entries))
        // (2 290 + 2 520 + 2 380) / 3 = 2 396,67 → « 2 397 » ; le jeudi en cours n'y entre pas.
        #expect(average.rounded(scale: 0) == 2397)
        #expect(NutritionFormat.kcal(average) == Decimal(2397).formatted(.number.precision(.fractionLength(0))))
        let goal = HistoryRules.goalDays(entries)
        #expect(goal.inGoal == 3)
        #expect(goal.withTarget == 3)
    }

    @Test func listedDaysStopAtTodayMostRecentFirst() {
        let listed = HistoryRules.listedDays(figmaWeek())
        #expect(listed.map(\.date.description) == ["2026-11-27", "2026-11-26", "2026-11-25", "2026-11-24"])
        #expect(listed.first?.status == .today)
        #expect(listed.map(\.activityMinutes) == [0, 0, 50, 0])
    }

    @Test func noFinishedDayGivesNoAverage() {
        let entries = figmaWeek(today: day("2026-11-24"))
        #expect(HistoryRules.average(entries) == nil)
        #expect(HistoryRules.goalDays(entries).withTarget == 0)
    }

    @Test func dayWithoutTargetIsLeftOutOfTheGoalCount() {
        let entries = [
            HistoryDayEntry(date: day("2026-11-24"), consumedKcal: 2300, burnedKcal: 0, burnedIncomplete: false, sessions: 0,
                            activityMinutes: 0, mealsCount: 2, targetKcal: nil, status: .finished),
            HistoryDayEntry(date: day("2026-11-25"), consumedKcal: 3000, burnedKcal: 0, burnedIncomplete: false, sessions: 0,
                            activityMinutes: 0, mealsCount: 2, targetKcal: 2440, status: .finished),
        ]
        let goal = HistoryRules.goalDays(entries)
        #expect(goal.inGoal == 0)
        #expect(goal.withTarget == 1)
        // La moyenne compte aussi le jour sans cible : (2 300 + 3 000) / 2.
        #expect(HistoryRules.average(entries) == 2650)
    }

    @Test func weekRunsFromMondayToSunday() {
        let week = HistoryWindow.week(containing: day("2026-12-09"))
        #expect(week.from == day("2026-12-07"))
        #expect(week.to == day("2026-12-13"))
        #expect(week.groupBy == .day)
        #expect(week.previous.from == day("2026-11-30"))
        #expect(week.next.from == day("2026-12-14"))
    }

    @Test func monthAsksEveryCivilDay() {
        let december = HistoryWindow.month(containing: day("2026-12-09"))
        #expect(december.from == day("2026-12-01"))
        #expect(december.to == day("2026-12-31"))
        #expect(december.dayCount == 31)
        #expect(december.groupBy == .day)
        #expect(december.next.from == day("2027-01-01"))
        #expect(HistoryWindow.month(containing: day("2027-01-15")).previous.from == day("2026-12-01"))
        #expect(HistoryWindow.month(containing: day("2028-02-10")).to == day("2028-02-29"))
    }

    @Test func rangeGroupsByDayUpTo62DaysThenByWeek() {
        #expect(HistoryWindow.range(from: day("2026-11-01"), to: day("2026-11-07")).groupBy == .day)
        let sixtyTwo = HistoryWindow.range(from: day("2026-10-01"), to: day("2026-10-01").adding(days: 61))
        #expect(sixtyTwo.dayCount == 62)
        #expect(sixtyTwo.groupBy == .day)
        let hundred = HistoryWindow.range(from: day("2026-08-01"), to: day("2026-08-01").adding(days: 99))
        #expect(hundred.dayCount == 100)
        #expect(hundred.groupBy == .week)
    }

    @Test func dayCountCrossesMonthsAndYears() {
        #expect(day("2026-12-30").days(to: day("2027-01-02")) == 3)
        #expect(day("2027-01-02").days(to: day("2026-12-30")) == -3)
        #expect(day("2026-12-09").firstOfMonth == day("2026-12-01"))
    }
}
