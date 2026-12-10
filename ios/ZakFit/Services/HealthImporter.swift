import Foundation

enum HealthAuthorizationState: Equatable {
    case unavailable
    // La feuille d'autorisation de Santé n'a jamais été montrée.
    case notRequested
    // Déjà demandée. L'écriture se lit type par type ; la lecture reste secrète (HealthKit).
    case requested(canWriteWorkouts: Bool, canWriteWeight: Bool)
}

struct HealthWorkoutSample: Equatable {
    let uuid: UUID
    // Nom du cas Swift du type (HealthWorkoutTypeName).
    let typeName: String
    let start: Date
    let duration: TimeInterval
    let kcal: Double?
}

struct HealthWeightSample: Equatable {
    let uuid: UUID
    let date: Date
    let kg: Double
}

struct HealthEnergyDay: Equatable {
    let day: LocalDate
    let kcal: Double
}

// Échec propre à Santé (les échecs de l'API restent des AppError).
enum HealthImportError: Error, Equatable {
    case unavailable
    case notAuthorized
    case readFailed

    var message: LocalizedStringResource {
        switch self {
        case .unavailable:
            LocalizedStringResource("L'app Santé n'est pas disponible sur cet appareil.", comment: "Import Santé : HealthKit absent (iPad sans Santé, par exemple).")
        case .notAuthorized:
            LocalizedStringResource("Autorise d'abord ZakFit à accéder à Santé.", comment: "Import Santé : la feuille d'autorisation n'a jamais été montrée.")
        case .readFailed:
            LocalizedStringResource("La lecture dans Santé a échoué. Réessaie plus tard.", comment: "Import Santé : une requête HealthKit a échoué.")
        }
    }
}

// Bilan d'un import, cumulé sur tous les lots.
struct HealthImportSummary: Equatable {
    var workouts = ActivityImportResult()
    var weighIns = WeighInImportResult()
    var activeEnergy = ActiveEnergyImportResult()
}

// Lit Santé sur une fenêtre et envoie aux 3 routes d'import, par lots bornés.
// Aucune lecture HealthKit sans consentement santé actif, vérifié auprès de l'API juste avant (RG10).
struct HealthImporter {
    // Premier import d'une session : 30 jours.
    static let firstWindow: TimeInterval = 30 * 24 * 3600
    // Les imports suivants reprennent un jour avant la fin du précédent : une donnée synchronisée en retard
    // (montre) n'est pas perdue, et l'API écarte les doublons.
    static let overlap: TimeInterval = 24 * 3600

    let healthKit: HealthKitService
    let importService: HealthImportService
    let consentService: HealthConsentService

    struct Outcome: Equatable {
        let summary: HealthImportSummary
        // Début de la fenêtre du prochain import (gardé en mémoire seulement).
        let nextStart: Date
    }

    // `since` : début de la fenêtre, nil au premier import de la session.
    func run(since: Date?, timeZone: TimeZone) async throws -> Outcome {
        let consents = try await consentService.fetchConsents()
        guard consents.contains(where: \.isActive) else { throw AppError.conflict(reason: .healthConsentRequired) }
        guard healthKit.isAvailable else { throw HealthImportError.unavailable }
        guard case .requested = await healthKit.authorizationState() else { throw HealthImportError.notAuthorized }

        let now = Date()
        let start = min(since ?? now.addingTimeInterval(-Self.firstWindow), now)
        var summary = HealthImportSummary()

        let workouts = try await read { try await healthKit.workouts(from: start, to: now) }
        let workoutInputs = Self.workoutInputs(workouts)
        for batch in workoutInputs.chunked(into: HealthImportLimits.workoutsPerBatch) {
            summary.workouts = summary.workouts + (try await importService.importWorkouts(batch))
        }

        let weights = try await read { try await healthKit.weights(from: start, to: now) }
        let weighInInputs = Self.weighInInputs(weights, timeZone: timeZone)
        for batch in weighInInputs.chunked(into: HealthImportLimits.weighInsPerBatch) {
            summary.weighIns = summary.weighIns + (try await importService.importWeighIns(batch))
        }

        let days = try await read { try await healthKit.activeEnergy(from: start, to: now, timeZone: timeZone) }
        let dayInputs = days
            .sorted { $0.day < $1.day }
            .map { ActiveEnergyDayInput(day: $0.day, kcal: Self.rounded($0.kcal)) }
        for batch in dayInputs.chunked(into: HealthImportLimits.activeEnergyDaysPerBatch) {
            summary.activeEnergy = summary.activeEnergy + (try await importService.importActiveEnergy(batch))
        }

        return Outcome(summary: summary, nextStart: now.addingTimeInterval(-Self.overlap))
    }

    private func read<T>(_ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw HealthImportError.readFailed
        }
    }

    // Durée en minutes entières, arrondie. Une séance hors de 1 à 600 minutes est refusée par l'API (comptée).
    static func workoutInputs(_ samples: [HealthWorkoutSample]) -> [HealthWorkoutInput] {
        samples
            .sorted { $0.start < $1.start }
            .map {
                HealthWorkoutInput(
                    healthUUID: $0.uuid,
                    healthWorkoutType: $0.typeName,
                    performedAt: $0.start,
                    durationMin: Int(($0.duration / 60).rounded()),
                    kcal: $0.kcal.map(rounded)
                )
            }
    }

    // Une pesée par jour local (RG39) : la plus récente du jour.
    static func weighInInputs(_ samples: [HealthWeightSample], timeZone: TimeZone) -> [HealthWeighInInput] {
        var latest: [LocalDate: HealthWeightSample] = [:]
        for sample in samples {
            let day = LocalDate(sample.date, in: timeZone)
            if let kept = latest[day], kept.date >= sample.date { continue }
            latest[day] = sample
        }
        return latest
            .sorted { $0.key < $1.key }
            .map { HealthWeighInInput(healthUUID: $0.value.uuid, weighedOn: $0.key, weightKg: rounded($0.value.kg)) }
    }

    // L'API garde 2 décimales : on arrondit avant l'envoi, pour un JSON lisible.
    static func rounded(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
