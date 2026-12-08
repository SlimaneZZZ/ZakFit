import Foundation
import Testing
@testable import ZakFit

struct LocalDateTests {
    @Test(arguments: ["2026-02-31", "2026-02-29", "2026-13-01", "2026-12-7", "26-12-07", "2026-12-07T00:00", "aaaa-bb-cc", "2026-+1-07", ""])
    func refusesImpossibleOrMalformedDay(text: String) {
        #expect(LocalDate(text) == nil)
    }

    @Test func acceptsLeapDay() throws {
        let day = try #require(LocalDate("2028-02-29"))
        #expect(day.year == 2028 && day.month == 2 && day.day == 29)
    }

    @Test func encodesAndDecodesAsPlainDay() throws {
        let day = try #require(LocalDate(year: 2026, month: 12, day: 7))
        let data = try JSONEncoder().encode(day)
        #expect(String(decoding: data, as: UTF8.self) == "\"2026-12-07\"")
        #expect(try JSONDecoder().decode(LocalDate.self, from: data) == day)
        #expect(day.description == "2026-12-07")
    }

    @Test func decodingAnImpossibleDayFails() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(LocalDate.self, from: Data("\"2026-02-31\"".utf8))
        }
    }

    // 23 h 30 UTC le 7 décembre, c'est déjà le 8 à Paris (UTC+1).
    @Test func instantGivesTheDayOfTheProfileTimeZone() throws {
        let instant = try Date("2026-12-07T23:30:00Z", strategy: .iso8601)
        let paris = try #require(TimeZone(identifier: "Europe/Paris"))
        #expect(LocalDate(instant, in: paris) == LocalDate("2026-12-08"))
        #expect(LocalDate(instant, in: try #require(TimeZone(identifier: "UTC"))) == LocalDate("2026-12-07"))
    }

    @Test(arguments: [
        ("2026-12-31", 1, "2027-01-01"),
        ("2026-03-01", -1, "2026-02-28"),
        ("2028-03-01", -1, "2028-02-29"),
        ("2026-03-28", 2, "2026-03-30"),
        ("2026-12-07", 0, "2026-12-07"),
        ("2026-12-07", -30, "2026-11-07"),
    ])
    func addingDaysCrossesMonthsAndYears(start: String, days: Int, expected: String) throws {
        let day = try #require(LocalDate(start))
        #expect(day.adding(days: days).description == expected)
    }

    @Test func ordersDays() throws {
        let earlier = try #require(LocalDate("2026-11-30"))
        let later = try #require(LocalDate("2026-12-01"))
        #expect(earlier < later)
        #expect(max(earlier, later) == later)
    }
}
