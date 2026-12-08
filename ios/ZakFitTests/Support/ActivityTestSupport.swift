import Foundation
import Synchronization
@testable import ZakFit

// Session, horloge et faux Santé pour les tests des écrans Activités.
@MainActor
enum ActivityTestSupport {
    // 10 h UTC le mardi 8 décembre 2026 : 11 h à Paris.
    static let now = MealScreenSupport.instant("2026-12-08T10:00:00Z")
    static let clock = FixedClock(instant: now)
    static let today = LocalDate("2026-12-08")!

    static func session(healthConsent: Bool = true) -> SessionStore {
        let base = MealScreenSupport.profile()
        let profile = UserProfile(
            id: base.id, firstName: base.firstName, lastName: base.lastName, email: base.email,
            role: base.role, status: base.status, timeZone: base.timeZone,
            healthConsentActive: healthConsent, calorieGoalDefined: true
        )
        let tokenStore = InMemoryTokenStore(token: "jwt")
        return SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(),
            initialState: .signedIn(profile)
        )
    }

    static func activity(
        _ type: ActivityType,
        hoursAgo: Double,
        minutes: Int,
        kcal: Decimal? = 100,
        status: KcalStatus = .entered,
        source: ActivitySource = .manual
    ) -> Activity {
        FakeActivityRepository.make(
            type: type, performedAt: now - hoursAgo * 3600, durationMin: minutes,
            kcal: kcal, status: status, source: source
        )
    }
}

// Faux Santé local aux tests : garde les séances reçues et renvoie l'UUID choisi, ou lève une erreur.
final class RecordingHealthService: HealthService {
    struct Workout: Equatable {
        let compendiumCode: String
        let start: Date
        let durationMin: Int
        let kcal: Double?
    }

    struct Failure: Error {}

    private let result: Result<UUID?, Failure>
    private let log = Mutex<[Workout]>([])

    init(result: Result<UUID?, Failure>) {
        self.result = result
    }

    var workouts: [Workout] { log.withLock { $0 } }

    var isAvailable: Bool { true }

    func requestAuthorization() async throws {}

    func saveWorkout(compendiumCode: String, start: Date, durationMin: Int, kcal: Double?) async throws -> UUID? {
        log.withLock { $0.append(Workout(compendiumCode: compendiumCode, start: start, durationMin: durationMin, kcal: kcal)) }
        return try result.get()
    }

    func saveWeight(kg: Double, day: LocalDate, timeZone: TimeZone) async throws -> UUID? { nil }
}
