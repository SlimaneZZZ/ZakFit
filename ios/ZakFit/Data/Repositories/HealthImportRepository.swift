import Foundation

// Les 3 routes d'import de Santé. Un lot vide n'est jamais envoyé (l'API le refuse) : c'est à l'appelant de trier.
protocol HealthImportRepository: Sendable {
    func importWorkouts(_ workouts: [HealthWorkoutInput]) async throws -> ActivityImportResult
    func importWeighIns(_ weighIns: [HealthWeighInInput]) async throws -> WeighInImportResult
    func importActiveEnergy(_ days: [ActiveEnergyDayInput]) async throws -> ActiveEnergyImportResult
}

// Bornes des lots fixées par l'API (ImportHealthActivitiesDTO, ImportHealthWeighInsDTO, ImportActiveEnergyDTO).
enum HealthImportLimits {
    static let workoutsPerBatch = 500
    static let weighInsPerBatch = 500
    static let activeEnergyDaysPerBatch = 400
}

struct APIHealthImportRepository: HealthImportRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func importWorkouts(_ workouts: [HealthWorkoutInput]) async throws -> ActivityImportResult {
        try await client.send(.importWorkouts(ImportWorkoutsRequest(workouts: workouts)))
    }

    func importWeighIns(_ weighIns: [HealthWeighInInput]) async throws -> WeighInImportResult {
        try await client.send(.importWeighIns(ImportWeighInsRequest(weighIns: weighIns)))
    }

    func importActiveEnergy(_ days: [ActiveEnergyDayInput]) async throws -> ActiveEnergyImportResult {
        try await client.send(.importActiveEnergy(ImportActiveEnergyRequest(days: days)))
    }
}

// Sans HealthKit, rien n'est jamais lu, donc rien n'est envoyé : réponses vides.
struct UnavailableHealthImportRepository: HealthImportRepository {
    func importWorkouts(_ workouts: [HealthWorkoutInput]) async throws -> ActivityImportResult {
        ActivityImportResult(received: workouts.count)
    }

    func importWeighIns(_ weighIns: [HealthWeighInInput]) async throws -> WeighInImportResult {
        WeighInImportResult(received: weighIns.count)
    }

    func importActiveEnergy(_ days: [ActiveEnergyDayInput]) async throws -> ActiveEnergyImportResult {
        ActiveEnergyImportResult(received: days.count)
    }
}
