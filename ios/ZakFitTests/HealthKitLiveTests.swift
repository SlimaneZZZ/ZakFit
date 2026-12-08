import Foundation
import HealthKit
import Testing
@testable import ZakFit

// Vrai HealthKit du simulateur : écriture d'une séance (HKWorkoutBuilder) et d'une pesée, puis relecture.
// Lancé seulement à la demande (TEST_RUNNER_ZAKFIT_HEALTHKIT_LIVE=1), après avoir autorisé ZakFit dans la feuille
// de Santé, et sans tests en parallèle (le clone du simulateur n'a pas l'autorisation).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ZAKFIT_HEALTHKIT_LIVE"] == "1"))
struct HealthKitLiveTests {
    @Test func writtenWorkoutAndWeightAreNotReadBack() async throws {
        let service = HealthKitService()
        let state = await service.authorizationState()
        #expect(state == .requested(canWriteWorkouts: true, canWriteWeight: true))

        let start = Date().addingTimeInterval(-2 * 3600)
        let workoutUUID = try #require(try await service.saveWorkout(compendiumCode: "12050", start: start, durationMin: 30, kcal: 300))
        let zone = TimeZone(identifier: "Europe/Paris")!
        let weightUUID = try #require(try await service.saveWeight(kg: 86.4, day: LocalDate(Date(), in: zone).adding(days: -1), timeZone: zone))

        // La séance existe dans Santé, avec le type et l'énergie écrits.
        let store = HKHealthStore()
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForObject(with: workoutUUID))],
            sortDescriptors: []
        )
        let saved = try #require(try await descriptor.result(for: store).first)
        #expect(saved.workoutActivityType == .running)
        #expect(saved.duration == 30 * 60)
        #expect(saved.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) == 300)
        #expect(saved.sourceRevision.source == HKSource.default())

        // Relue par l'import : écartée (source ZakFit), comme la pesée.
        let workouts = try await service.workouts(from: start.addingTimeInterval(-3600), to: Date())
        #expect(!workouts.contains { $0.uuid == workoutUUID })
        let weights = try await service.weights(from: Date().addingTimeInterval(-3 * 24 * 3600), to: Date())
        #expect(!weights.contains { $0.uuid == weightUUID })
    }
}
