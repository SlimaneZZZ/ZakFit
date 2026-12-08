import Foundation
import Testing
@testable import ZakFit

// Oracles du lot HealthKit sur la vraie API locale (décision Q8 : faux Santé + vraie API).
// Lancé seulement à la demande : TEST_RUNNER_ZAKFIT_ORACLE_SECRETS=<fichier JSON des comptes jetables>.
// Le fichier (hors dépôt) donne, par compte, un jeton ; le test n'affiche jamais ni jeton ni mot de passe.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ZAKFIT_ORACLE_SECRETS"] != nil), .serialized)
struct HealthLiveAPIOracleTests {
    private static let baseURL = URL(string: "http://127.0.0.1:8090")!

    private struct Account: Decodable {
        let token: String
    }

    private struct ActivityTypeRow: Decodable {
        let id: UUID
        let compendiumCode: String
    }

    private struct CreateActivity: Encodable, Sendable {
        let activityTypeID: UUID
        let performedAt: Date
        let durationMin: Int
        let healthUUID: UUID
    }

    private struct CreateWeighIn: Encodable, Sendable {
        let weighedOn: LocalDate
        let weightKg: Double
        let healthUUID: UUID
    }

    private struct Created: Decodable {
        let id: UUID
    }

    private func client(_ label: String) throws -> APIClient {
        let path = try #require(ProcessInfo.processInfo.environment["ZAKFIT_ORACLE_SECRETS"])
        let accounts = try JSONDecoder().decode([String: Account].self, from: Data(contentsOf: URL(filePath: path)))
        let token = try #require(accounts[label]?.token)
        return APIClient(baseURL: Self.baseURL, tokenStore: InMemoryTokenStore(token: token))
    }

    private func record(_ lines: [String]) throws {
        let path = try #require(ProcessInfo.processInfo.environment["ZAKFIT_ORACLE_SECRETS"])
        let output = URL(filePath: path).deletingLastPathComponent().appending(path: "lotC-oracles-live.txt")
        let previous = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        try (previous + lines.joined(separator: "\n") + "\n").write(to: output, atomically: true, encoding: .utf8)
    }

    @Test func importOraclesOnRealAPI() async throws {
        let client = try client("main")
        let now = Date()
        let zone = TimeZone(identifier: "Europe/Paris")!
        let today = LocalDate(now, in: zone)
        let day: TimeInterval = 24 * 3600

        // Séance et pesée « écrites par ZakFit » : saisies avec un UUID Santé (RG33).
        let types: [ActivityTypeRow] = try await client.send(APIRequest(method: .get, path: "/appios/activity-types", access: .authenticated))
        let running = try #require(types.first { $0.compendiumCode == "12050" })
        let ownWorkout = UUID()
        let _: Created = try await client.send(APIRequest(
            method: .post, path: "/appios/activities", access: .authenticated,
            body: CreateActivity(activityTypeID: running.id, performedAt: now - 3 * 3600, durationMin: 30, healthUUID: ownWorkout)
        ))
        let ownWeight = UUID()
        let _: Created = try await client.send(APIRequest(
            method: .post, path: "/appios/weigh-ins", access: .authenticated,
            body: CreateWeighIn(weighedOn: today.adding(days: -5), weightKg: 86.4, healthUUID: ownWeight)
        ))

        let reader = FakeHealthService(
            workouts: [
                HealthWorkoutSample(uuid: UUID(), typeName: "running", start: now - 2 * day, duration: 45 * 60, kcal: 538),
                HealthWorkoutSample(uuid: UUID(), typeName: "yoga", start: now - day, duration: 30 * 60, kcal: nil),
                HealthWorkoutSample(uuid: UUID(), typeName: "golf", start: now - day, duration: 120 * 60, kcal: 600),
                HealthWorkoutSample(uuid: ownWorkout, typeName: "running", start: now - 3 * 3600, duration: 30 * 60, kcal: 300),
            ],
            weights: [
                HealthWeightSample(uuid: UUID(), date: (today.adding(days: -3)).noon(in: zone), kg: 86.9),
                HealthWeightSample(uuid: UUID(), date: (today.adding(days: -2)).noon(in: zone), kg: 86.6),
                HealthWeightSample(uuid: ownWeight, date: (today.adding(days: -5)).noon(in: zone), kg: 86.4),
            ],
            energyDays: [
                HealthEnergyDay(day: today.adding(days: -2), kcal: 612.3),
                HealthEnergyDay(day: today.adding(days: -1), kcal: 488),
                HealthEnergyDay(day: today, kcal: 215),
            ]
        )
        let repository = APIHealthImportRepository(client: client)
        let importer = HealthImporter(
            reader: reader,
            repository: repository,
            consentRepository: APIHealthConsentRepository(client: client),
            clock: SystemClock()
        )

        let first = try await importer.run(since: nil, timeZone: zone).summary
        #expect(first.workouts.received == 4)
        #expect(first.workouts.imported == 2)
        #expect(first.workouts.skippedUnmapped == 1)
        #expect(first.workouts.skippedOwnSource == 1)
        #expect(first.weighIns.imported == 2)
        #expect(first.weighIns.skippedOwnSource == 1)
        #expect(first.activeEnergy.imported == 3)

        let second = try await importer.run(since: nil, timeZone: zone).summary
        #expect(second.workouts.skippedDuplicates == 2)
        #expect(second.workouts.skippedUnmapped == 1)
        #expect(second.workouts.skippedOwnSource == 1)
        #expect(second.workouts.imported == 0)
        #expect(second.weighIns.skippedDuplicates == 2)
        #expect(second.weighIns.skippedOwnSource == 1)
        #expect(second.activeEnergy.updated == 3)

        // Lot répété tel quel : skippedDuplicates égal au nombre reçu.
        let mapped = HealthImporter.workoutInputs(Array(try await reader.workouts(from: now - 3 * day, to: now).prefix(2)))
        let repeated = try await repository.importWorkouts(mapped)
        #expect(repeated.skippedDuplicates == repeated.received)

        try record([
            "== \(now.formatted(.iso8601)) compte main ==",
            "1er import  séances \(first.workouts)",
            "1er import  pesées  \(first.weighIns)",
            "1er import  énergie \(first.activeEnergy)",
            "2e import   séances \(second.workouts)",
            "2e import   pesées  \(second.weighIns)",
            "2e import   énergie \(second.activeEnergy)",
            "lot répété  séances \(repeated)",
        ])
    }

    @Test func importWithoutConsentIsRefused() async throws {
        let client = try client("noconsent")
        let reader = FakeHealthService(workouts: [
            HealthWorkoutSample(uuid: UUID(), typeName: "running", start: Date() - 3600, duration: 1800, kcal: nil),
        ])
        let repository = APIHealthImportRepository(client: client)
        let importer = HealthImporter(
            reader: reader,
            repository: repository,
            consentRepository: APIHealthConsentRepository(client: client),
            clock: SystemClock()
        )
        await #expect(throws: AppError.conflict(reason: .healthConsentRequired)) {
            try await importer.run(since: nil, timeZone: .current)
        }
        let healthCalls = reader.callCount
        #expect(healthCalls == 0)

        // L'API elle-même répond 409 sur les 3 routes.
        var conflicts = 0
        do { _ = try await repository.importWorkouts([HealthWorkoutInput(healthUUID: UUID(), healthWorkoutType: "running", performedAt: .now - 3600, durationMin: 30, kcal: nil)]) } catch AppError.conflict(.healthConsentRequired) { conflicts += 1 }
        do { _ = try await repository.importWeighIns([HealthWeighInInput(healthUUID: UUID(), weighedOn: LocalDate(.now, in: .current), weightKg: 80)]) } catch AppError.conflict(.healthConsentRequired) { conflicts += 1 }
        do { _ = try await repository.importActiveEnergy([ActiveEnergyDayInput(day: LocalDate(.now, in: .current), kcal: 100)]) } catch AppError.conflict(.healthConsentRequired) { conflicts += 1 }
        #expect(conflicts == 3)

        try record(["== compte noconsent == import refusé avant lecture Santé (appels HealthKit : \(healthCalls)), 409 sur les 3 routes : \(conflicts)/3"])
    }
}
