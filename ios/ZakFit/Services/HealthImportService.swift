import Foundation

// Bornes des lots fixées par l'API (ImportHealthActivitiesDTO, ImportHealthWeighInsDTO, ImportActiveEnergyDTO).
enum HealthImportLimits {
    static let workoutsPerBatch = 500
    static let weighInsPerBatch = 500
    static let activeEnergyDaysPerBatch = 400
}

// Les 3 routes d'import de Santé. Un lot vide n'est jamais envoyé (l'API le refuse) : c'est à l'appelant de trier.
// Pendant la visite, rien n'est envoyé.
struct HealthImportService {
    private let apiClient: APIClient
    private let sessionStore: SessionStore?

    init(apiClient: APIClient, sessionStore: SessionStore? = nil) {
        self.apiClient = apiClient
        self.sessionStore = sessionStore
    }

    // Sans session (aperçus SwiftUI), le Service se comporte comme pendant la visite.
    private var isGuest: Bool {
        get async { await sessionStore?.isGuest ?? true }
    }

    func importWorkouts(_ workouts: [HealthWorkoutInput]) async throws -> ActivityImportResult {
        guard await !isGuest else { throw AppError.actionDenied }
        return try await apiClient.request(
            path: "/appios/activities/import",
            method: .post,
            body: ImportWorkoutsRequest(workouts: workouts),
            conflictReason: .healthConsentRequired
        )
    }

    func importWeighIns(_ weighIns: [HealthWeighInInput]) async throws -> WeighInImportResult {
        guard await !isGuest else { throw AppError.actionDenied }
        return try await apiClient.request(
            path: "/appios/weigh-ins/import",
            method: .post,
            body: ImportWeighInsRequest(weighIns: weighIns),
            conflictReason: .healthConsentRequired
        )
    }

    func importActiveEnergy(_ days: [ActiveEnergyDayInput]) async throws -> ActiveEnergyImportResult {
        guard await !isGuest else { throw AppError.actionDenied }
        return try await apiClient.request(
            path: "/appios/active-energy-days/import",
            method: .post,
            body: ImportActiveEnergyRequest(days: days),
            conflictReason: .healthConsentRequired
        )
    }
}
