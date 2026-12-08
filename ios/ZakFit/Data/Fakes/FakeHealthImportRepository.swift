import Foundation
import Synchronization

#if DEBUG
// Faux import, avec les règles de l'API (ActivityService.importWorkouts, WeighInService.importWeighIns) :
// 409 sans consentement, UUID écrit par ZakFit, doublon, type sans équivalent (table Q1), une pesée par jour.
final class FakeHealthImportRepository: HealthImportRepository {
    // Les 20 noms de la table de l'API (HealthWorkoutMapping, décision Q1).
    static let mappedWorkoutTypes: Set<String> = [
        "walking", "hiking", "running", "cycling", "swimming", "rowing", "elliptical",
        "highIntensityIntervalTraining", "jumpRope", "traditionalStrengthTraining", "functionalStrengthTraining",
        "crossTraining", "yoga", "pilates", "soccer", "basketball", "tennis", "socialDance", "cardioDance", "boxing",
    ]

    private struct State {
        var consentActive: Bool
        var failure: AppError?
        // UUID portés par une saisie de l'app (séance ou pesée « manual »).
        var ownUUIDs: Set<UUID>
        var importedWorkouts: Set<UUID> = []
        var weighInsByDay: [LocalDate: UUID] = [:]
        var energyDays: [LocalDate: Double] = [:]
        var workoutBatches: [[HealthWorkoutInput]] = []
        var weighInBatches: [[HealthWeighInInput]] = []
        var energyBatches: [[ActiveEnergyDayInput]] = []
    }

    private let state: Mutex<State>

    init(consentActive: Bool = true, ownUUIDs: Set<UUID> = [], failure: AppError? = nil) {
        state = Mutex(State(consentActive: consentActive, failure: failure, ownUUIDs: ownUUIDs))
    }

    var workoutBatches: [[HealthWorkoutInput]] { state.withLock { $0.workoutBatches } }
    var weighInBatches: [[HealthWeighInInput]] { state.withLock { $0.weighInBatches } }
    var energyBatches: [[ActiveEnergyDayInput]] { state.withLock { $0.energyBatches } }

    func setConsentActive(_ active: Bool) {
        state.withLock { $0.consentActive = active }
    }

    func importWorkouts(_ workouts: [HealthWorkoutInput]) async throws -> ActivityImportResult {
        try state.withLock { state in
            try Self.check(state, count: workouts.count, max: HealthImportLimits.workoutsPerBatch)
            state.workoutBatches.append(workouts)
            var result = ActivityImportResult(received: workouts.count)
            for workout in workouts {
                if state.ownUUIDs.contains(workout.healthUUID) {
                    result.skippedOwnSource += 1
                } else if state.importedWorkouts.contains(workout.healthUUID) {
                    result.skippedDuplicates += 1
                } else if !Self.mappedWorkoutTypes.contains(workout.healthWorkoutType) {
                    result.skippedUnmapped += 1
                } else if !(1...600).contains(workout.durationMin) {
                    result.rejected.append(ImportRejection(reference: workout.healthUUID.uuidString, reason: "durée"))
                } else {
                    state.importedWorkouts.insert(workout.healthUUID)
                    result.imported += 1
                }
            }
            return result
        }
    }

    func importWeighIns(_ weighIns: [HealthWeighInInput]) async throws -> WeighInImportResult {
        try state.withLock { state in
            try Self.check(state, count: weighIns.count, max: HealthImportLimits.weighInsPerBatch)
            state.weighInBatches.append(weighIns)
            var result = WeighInImportResult(received: weighIns.count)
            for weighIn in weighIns {
                if state.ownUUIDs.contains(weighIn.healthUUID) {
                    result.skippedOwnSource += 1
                } else if state.weighInsByDay[weighIn.weighedOn] == weighIn.healthUUID {
                    result.skippedDuplicates += 1
                } else if state.weighInsByDay[weighIn.weighedOn] != nil {
                    state.weighInsByDay[weighIn.weighedOn] = weighIn.healthUUID
                    result.updated += 1
                } else {
                    state.weighInsByDay[weighIn.weighedOn] = weighIn.healthUUID
                    result.imported += 1
                }
            }
            return result
        }
    }

    func importActiveEnergy(_ days: [ActiveEnergyDayInput]) async throws -> ActiveEnergyImportResult {
        try state.withLock { state in
            try Self.check(state, count: days.count, max: HealthImportLimits.activeEnergyDaysPerBatch)
            state.energyBatches.append(days)
            var result = ActiveEnergyImportResult(received: days.count)
            for day in days {
                if state.energyDays[day.day] == nil { result.imported += 1 } else { result.updated += 1 }
                state.energyDays[day.day] = day.kcal
            }
            return result
        }
    }

    private static func check(_ state: State, count: Int, max: Int) throws {
        if let failure = state.failure { throw failure }
        guard (1...max).contains(count) else { throw AppError.validation(reason: "lot de 1 à \(max)") }
        guard state.consentActive else { throw AppError.conflict(reason: .healthConsentRequired) }
    }
}
#endif
