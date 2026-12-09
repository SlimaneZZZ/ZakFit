import Foundation
import Testing
@testable import ZakFit

// Dates de la copie d'une séance dans Santé (réserve HealthKit C5 du 08/12).
// L'éditeur part de « début = maintenant » : sans correction, la copie finirait dans le futur.
struct HealthKitServiceTests {
    private let now = Date(timeIntervalSince1970: 1_796_724_000)
    private let minute: TimeInterval = 60

    @Test func workoutStartedTenMinutesAgoForFortyFiveMinutesEndsNow() {
        let interval = HealthKitService.workoutInterval(start: now - 10 * minute, durationMin: 45, now: now)
        #expect(interval.end == now)
        #expect(interval.start == now - 45 * minute)
        #expect(interval.duration == 45 * minute)
    }

    // Cas par défaut de l'éditeur : début = maintenant.
    @Test func workoutStartingNowEndsNow() {
        let interval = HealthKitService.workoutInterval(start: now, durationMin: 30, now: now)
        #expect(interval.end == now)
        #expect(interval.start == now - 30 * minute)
    }

    @Test func pastWorkoutKeepsItsDates() {
        let start = now - 3 * 3600
        let interval = HealthKitService.workoutInterval(start: start, durationMin: 45, now: now)
        #expect(interval.start == start)
        #expect(interval.end == start + 45 * minute)
    }

    @Test func workoutEndingExactlyNowKeepsItsDates() {
        let start = now - 45 * minute
        let interval = HealthKitService.workoutInterval(start: start, durationMin: 45, now: now)
        #expect(interval.start == start)
        #expect(interval.end == now)
    }
}
