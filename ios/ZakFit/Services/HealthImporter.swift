import Foundation
import Observation

// Lecture dans Santé pour l'import (UC26). Protocole à part : HealthService est figé pour les lots A et B.
// HealthKitService réalise les deux ; FakeHealthService aussi, pour les tests et les aperçus.
protocol HealthDataReader: Sendable {
    var isAvailable: Bool { get }
    // État connu de l'autorisation. La lecture n'est jamais révélée par HealthKit : seule la demande l'est.
    func authorizationState() async -> HealthAuthorizationState
    // Séances commencées dans [start, end], sans celles écrites par ZakFit (source HKSource.default()).
    func workouts(from start: Date, to end: Date) async throws -> [HealthWorkoutSample]
    // Pesées mesurées dans [start, end], sans celles écrites par ZakFit.
    func weights(from start: Date, to end: Date) async throws -> [HealthWeightSample]
    // Énergie active par jour local du fuseau donné, du jour de `start` à celui de `end`.
    func activeEnergy(from start: Date, to end: Date, timeZone: TimeZone) async throws -> [HealthEnergyDay]
}

enum HealthAuthorizationState: Equatable, Sendable {
    case unavailable
    // La feuille d'autorisation de Santé n'a jamais été montrée.
    case notRequested
    // Déjà demandée. L'écriture se lit type par type ; la lecture reste secrète (HealthKit).
    case requested(canWriteWorkouts: Bool, canWriteWeight: Bool)
}

struct HealthWorkoutSample: Equatable, Sendable {
    let uuid: UUID
    // Nom du cas Swift du type (HealthWorkoutTypeName).
    let typeName: String
    let start: Date
    let duration: TimeInterval
    let kcal: Double?
}

struct HealthWeightSample: Equatable, Sendable {
    let uuid: UUID
    let date: Date
    let kg: Double
}

struct HealthEnergyDay: Equatable, Sendable {
    let day: LocalDate
    let kcal: Double
}

// Sans HealthKit : rien à lire.
extension UnavailableHealthService: HealthDataReader {
    func authorizationState() async -> HealthAuthorizationState { .unavailable }
    func workouts(from start: Date, to end: Date) async throws -> [HealthWorkoutSample] { [] }
    func weights(from start: Date, to end: Date) async throws -> [HealthWeightSample] { [] }
    func activeEnergy(from start: Date, to end: Date, timeZone: TimeZone) async throws -> [HealthEnergyDay] { [] }
}

// Échec propre à Santé (les échecs de l'API restent des AppError).
enum HealthImportError: Error, Equatable, Sendable {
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
struct HealthImportSummary: Equatable, Sendable {
    var workouts = ActivityImportResult()
    var weighIns = WeighInImportResult()
    var activeEnergy = ActiveEnergyImportResult()
}

// Lit Santé sur une fenêtre et envoie aux 3 routes d'import, par lots bornés.
// Aucune lecture HealthKit sans consentement santé actif, vérifié auprès de l'API juste avant (RG10).
struct HealthImporter: Sendable {
    // Premier import d'une session : 30 jours.
    static let firstWindow: TimeInterval = 30 * 24 * 3600
    // Les imports suivants reprennent un jour avant la fin du précédent : une donnée synchronisée en retard
    // (montre) n'est pas perdue, et l'API écarte les doublons.
    static let overlap: TimeInterval = 24 * 3600

    let reader: any HealthDataReader
    let repository: any HealthImportRepository
    let consentRepository: any HealthConsentRepository
    let clock: any Clock

    struct Outcome: Equatable, Sendable {
        let summary: HealthImportSummary
        // Début de la fenêtre du prochain import (gardé en mémoire seulement).
        let nextStart: Date
    }

    // `since` : début de la fenêtre, nil au premier import de la session.
    func run(since: Date?, timeZone: TimeZone) async throws -> Outcome {
        let consents = try await consentRepository.fetchConsents()
        guard consents.contains(where: \.isActive) else { throw AppError.conflict(reason: .healthConsentRequired) }
        guard reader.isAvailable else { throw HealthImportError.unavailable }
        guard case .requested = await reader.authorizationState() else { throw HealthImportError.notAuthorized }

        let now = clock.now()
        let start = min(since ?? now.addingTimeInterval(-Self.firstWindow), now)
        var summary = HealthImportSummary()

        let workouts = try await read { try await reader.workouts(from: start, to: now) }
        let workoutInputs = Self.workoutInputs(workouts)
        for batch in workoutInputs.chunked(into: HealthImportLimits.workoutsPerBatch) {
            summary.workouts = summary.workouts + (try await repository.importWorkouts(batch))
        }

        let weights = try await read { try await reader.weights(from: start, to: now) }
        let weighInInputs = Self.weighInInputs(weights, timeZone: timeZone)
        for batch in weighInInputs.chunked(into: HealthImportLimits.weighInsPerBatch) {
            summary.weighIns = summary.weighIns + (try await repository.importWeighIns(batch))
        }

        let days = try await read { try await reader.activeEnergy(from: start, to: now, timeZone: timeZone) }
        let dayInputs = days
            .sorted { $0.day < $1.day }
            .map { ActiveEnergyDayInput(day: $0.day, kcal: Self.rounded($0.kcal)) }
        for batch in dayInputs.chunked(into: HealthImportLimits.activeEnergyDaysPerBatch) {
            summary.activeEnergy = summary.activeEnergy + (try await repository.importActiveEnergy(batch))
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

// État de l'import pour la session : dernier bilan et fenêtre, en mémoire seulement (rien sur le disque).
// Partagé par l'écran App Santé et le déclencheur automatique de MainTabView.
@MainActor
@Observable
final class HealthImportStore {
    private(set) var lastSummary: HealthImportSummary?
    private(set) var lastImportAt: Date?
    // Imports réussis depuis le lancement : un import terminé se voit même à la même heure.
    private(set) var completedImports = 0
    private(set) var isImporting = false
    private(set) var appError: AppError?
    private(set) var healthError: HealthImportError?

    @ObservationIgnored private let importer: HealthImporter
    @ObservationIgnored private var nextStart: Date?
    // Compte auquel appartiennent la fenêtre et le bilan : un autre compte repart de zéro.
    @ObservationIgnored private var ownerID: UUID?

    init(importer: HealthImporter) {
        self.importer = importer
    }

    var reader: any HealthDataReader { importer.reader }

    // « Importer maintenant ». Le message d'échec reste affiché jusqu'au prochain essai.
    func importNow(session: SessionStore) async {
        guard case .signedIn(let profile) = session.state, !isImporting else { return }
        adopt(profile)
        let generation = session.generation
        isImporting = true
        appError = nil
        healthError = nil
        defer { isImporting = false }
        do {
            let timeZone = TimeZone(identifier: profile.timeZone) ?? .current
            let outcome = try await importer.run(since: nextStart, timeZone: timeZone)
            guard generation == session.generation else { return }
            lastSummary = outcome.summary
            lastImportAt = importer.clock.now()
            completedImports += 1
            nextStart = outcome.nextStart
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                appError = error
            }
        } catch let error as HealthImportError {
            guard generation == session.generation else { return }
            healthError = error
        } catch {}
    }

    // À l'ouverture des onglets : seulement si le profil dit le consentement actif et si l'autorisation a déjà été
    // demandée (jamais de feuille Santé imposée au lancement). Un échec reste discret : il s'affiche dans App Santé.
    func importAutomatically(session: SessionStore) async {
        guard case .signedIn(let profile) = session.state, profile.healthConsentActive else { return }
        guard importer.reader.isAvailable, case .requested = await importer.reader.authorizationState() else { return }
        await importNow(session: session)
    }

    private func adopt(_ profile: UserProfile) {
        guard ownerID != profile.id else { return }
        ownerID = profile.id
        nextStart = nil
        lastSummary = nil
        lastImportAt = nil
        appError = nil
        healthError = nil
    }
}
