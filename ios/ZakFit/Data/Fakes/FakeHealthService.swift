import Foundation
import Synchronization

#if DEBUG
// Faux Santé, en mémoire : données à lire, écritures gardées, et compte des appels.
// Sert aux tests (aucun appel HealthKit sans consentement) et aux aperçus.
final class FakeHealthService: HealthService, HealthDataReader {
    struct SavedWorkout: Equatable, Sendable {
        let uuid: UUID
        let compendiumCode: String
        let start: Date
        let durationMin: Int
        let kcal: Double?
    }

    struct SavedWeight: Equatable, Sendable {
        let uuid: UUID
        let kg: Double
        let day: LocalDate
    }

    private struct State {
        var authorization: HealthAuthorizationState
        var workouts: [HealthWorkoutSample]
        var weights: [HealthWeightSample]
        var energyDays: [HealthEnergyDay]
        var readFailure: Bool = false
        // Tous les appels, lecture, écriture et autorisation.
        var callCount = 0
        var readWindows: [ClosedRange<Date>] = []
        var savedWorkouts: [SavedWorkout] = []
        var savedWeights: [SavedWeight] = []
    }

    private let state: Mutex<State>
    let isAvailable: Bool

    init(
        isAvailable: Bool = true,
        authorization: HealthAuthorizationState = .requested(canWriteWorkouts: true, canWriteWeight: true),
        workouts: [HealthWorkoutSample] = [],
        weights: [HealthWeightSample] = [],
        energyDays: [HealthEnergyDay] = []
    ) {
        self.isAvailable = isAvailable
        state = Mutex(State(
            authorization: isAvailable ? authorization : .unavailable,
            workouts: workouts,
            weights: weights,
            energyDays: energyDays
        ))
    }

    var callCount: Int { state.withLock { $0.callCount } }
    var readWindows: [ClosedRange<Date>] { state.withLock { $0.readWindows } }
    var savedWorkouts: [SavedWorkout] { state.withLock { $0.savedWorkouts } }
    var savedWeights: [SavedWeight] { state.withLock { $0.savedWeights } }

    func setWorkouts(_ workouts: [HealthWorkoutSample]) {
        state.withLock { $0.workouts = workouts }
    }

    func setReadFailure(_ fails: Bool) {
        state.withLock { $0.readFailure = fails }
    }

    // Données d'aperçu : 3 séances (dont un golf, non reconnu), 2 pesées et 3 jours d'énergie active.
    static func sample(now: Date = Date(), timeZone: TimeZone = .current) -> FakeHealthService {
        let day: TimeInterval = 24 * 3600
        let today = LocalDate(now, in: timeZone)
        return FakeHealthService(
            workouts: [
                HealthWorkoutSample(uuid: UUID(), typeName: "running", start: now - 3 * day, duration: 45 * 60, kcal: 512),
                HealthWorkoutSample(uuid: UUID(), typeName: "yoga", start: now - 2 * day, duration: 30 * 60, kcal: nil),
                HealthWorkoutSample(uuid: UUID(), typeName: "golf", start: now - day, duration: 120 * 60, kcal: 640),
            ],
            weights: [
                HealthWeightSample(uuid: UUID(), date: now - 7 * day, kg: 86.9),
                HealthWeightSample(uuid: UUID(), date: now - day, kg: 86.4),
            ],
            energyDays: [
                HealthEnergyDay(day: today.adding(days: -2), kcal: 612),
                HealthEnergyDay(day: today.adding(days: -1), kcal: 488),
                HealthEnergyDay(day: today, kcal: 215),
            ]
        )
    }

    // MARK: HealthService

    func requestAuthorization() async throws {
        state.withLock {
            $0.callCount += 1
            if $0.authorization == .notRequested {
                $0.authorization = .requested(canWriteWorkouts: true, canWriteWeight: true)
            }
        }
    }

    func saveWorkout(compendiumCode: String, start: Date, durationMin: Int, kcal: Double?) async throws -> UUID? {
        state.withLock { state in
            state.callCount += 1
            guard case .requested(canWriteWorkouts: true, canWriteWeight: _) = state.authorization else { return nil }
            let saved = SavedWorkout(uuid: UUID(), compendiumCode: compendiumCode, start: start, durationMin: durationMin, kcal: kcal)
            state.savedWorkouts.append(saved)
            return saved.uuid
        }
    }

    func saveWeight(kg: Double, day: LocalDate, timeZone: TimeZone) async throws -> UUID? {
        state.withLock { state in
            state.callCount += 1
            guard case .requested(canWriteWorkouts: _, canWriteWeight: true) = state.authorization else { return nil }
            let saved = SavedWeight(uuid: UUID(), kg: kg, day: day)
            state.savedWeights.append(saved)
            return saved.uuid
        }
    }

    // MARK: HealthDataReader

    func authorizationState() async -> HealthAuthorizationState {
        state.withLock {
            $0.callCount += 1
            return $0.authorization
        }
    }

    func workouts(from start: Date, to end: Date) async throws -> [HealthWorkoutSample] {
        try read(start, end) { state in state.workouts.filter { (start...end).contains($0.start) } }
    }

    func weights(from start: Date, to end: Date) async throws -> [HealthWeightSample] {
        try read(start, end) { state in state.weights.filter { (start...end).contains($0.date) } }
    }

    func activeEnergy(from start: Date, to end: Date, timeZone: TimeZone) async throws -> [HealthEnergyDay] {
        let first = LocalDate(start, in: timeZone)
        let last = LocalDate(end, in: timeZone)
        return try read(start, end) { state in state.energyDays.filter { $0.day >= first && $0.day <= last } }
    }

    private struct ReadFailure: Error {}

    private func read<T>(_ start: Date, _ end: Date, _ body: (State) -> T) throws -> T {
        try state.withLock { state in
            state.callCount += 1
            state.readWindows.append(start...end)
            if state.readFailure { throw ReadFailure() }
            return body(state)
        }
    }
}
#endif
