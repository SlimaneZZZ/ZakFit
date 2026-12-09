import Foundation
import HealthKit
import Testing
@testable import ZakFit

// Vrai HealthKit du simulateur : écriture d'une séance (HKWorkoutBuilder) et d'une pesée, puis relecture.
// Lancé seulement à la demande (TEST_RUNNER_ZAKFIT_HEALTHKIT_LIVE=1), sans tests en parallèle (le clone du
// simulateur n'a pas l'autorisation). Autoriser ZakFit dans la feuille de Santé avant le premier test ; le test C5
// la demande lui-même et peut donc l'afficher.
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

    // Réserve C5 du lot C : une séance commencée « maintenant » (cas par défaut de l'éditeur) est copiée
    // sur [maintenant − durée, maintenant], jamais dans le futur, avec sa durée et son énergie.
    @Test func workoutStartingNowIsCopiedEndingNow() async throws {
        let service = HealthKitService()
        // Sans effet si l'autorisation a déjà été donnée ; sinon la feuille de Santé s'affiche.
        try await service.requestAuthorization()
        let before = Date()
        let workoutUUID = try #require(try await service.saveWorkout(compendiumCode: "12050", start: before, durationMin: 20, kcal: 150))
        let after = Date()

        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForObject(with: workoutUUID))],
            sortDescriptors: []
        )
        let saved = try #require(try await descriptor.result(for: HKHealthStore()).first)
        #expect(saved.endDate >= before)
        #expect(saved.endDate <= after)
        #expect(saved.duration == 20 * 60)
        #expect(saved.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()) == 150)
    }
}
