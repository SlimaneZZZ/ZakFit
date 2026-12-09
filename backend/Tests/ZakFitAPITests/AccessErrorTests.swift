import Foundation
import Testing
@testable import ZakFitAPI

// Jour de fin d'un blocage daté : celui du fuseau de l'utilisateur, pas celui d'UTC (relecture R1, m2).
// Fonction pure : aucune base de test.
struct AccessErrorTests {
    private func instant(_ iso: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: iso))
    }

    // 15/12 à 23 h 30 UTC : déjà le 16/12 à Tokyo.
    @Test func blockedUntilFollowsTheUserTimeZoneEast() throws {
        let error = AccessError.blocked(until: try instant("2026-12-15T23:30:00Z"), timeZone: "Asia/Tokyo")
        #expect(error.blockedUntilDay == LocalDate(year: 2026, month: 12, day: 16))
        #expect(error.reason == "Ton compte est bloqué jusqu'au 16/12/2026.")
        #expect(error.code == "account_blocked")
    }

    // 15/12 à 5 h UTC : encore le 14/12 à Los Angeles.
    @Test func blockedUntilFollowsTheUserTimeZoneWest() throws {
        let error = AccessError.blocked(until: try instant("2026-12-15T05:00:00Z"), timeZone: "America/Los_Angeles")
        #expect(error.blockedUntilDay == LocalDate(year: 2026, month: 12, day: 14))
        #expect(error.reason == "Ton compte est bloqué jusqu'au 14/12/2026.")
    }

    // Blocage sans fin, suspension, accès admin, 401 et 429 : pas de jour.
    @Test func onlyADatedBlockHasADay() {
        #expect(AccessError.blocked(until: nil, timeZone: "Europe/Paris").blockedUntilDay == nil)
        #expect(AccessError.suspended.blockedUntilDay == nil)
        #expect(AccessError.adminOnly.code == "admin_only")
        #expect(AccessError.unauthorized.code == nil)
        #expect(AccessError.tooManyRequests.code == nil)
    }
}
