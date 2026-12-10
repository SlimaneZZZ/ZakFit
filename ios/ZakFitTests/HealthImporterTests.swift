import Foundation
import Testing
@testable import ZakFit

// Import Santé : règles de conversion des échantillons Santé en lots pour l'API, sans appel.
@MainActor
enum HealthTestSupport {
    static let now = try! Date("2026-12-08T17:00:00Z", strategy: .iso8601)
    static let day: TimeInterval = 24 * 3600
    static let paris = TimeZone(identifier: "Europe/Paris")!

    static func profile(consent: Bool) -> UserProfile {
        let sample = UserProfile.sample
        return UserProfile(
            id: sample.id, firstName: sample.firstName, lastName: sample.lastName, email: sample.email,
            role: sample.role, status: sample.status, timeZone: "Europe/Paris",
            healthConsentActive: consent, calorieGoalDefined: true
        )
    }

    static func workout(_ type: String, daysAgo: Double, minutes: Double = 45, kcal: Double? = 400, uuid: UUID = UUID()) -> HealthWorkoutSample {
        HealthWorkoutSample(uuid: uuid, typeName: type, start: now - daysAgo * day, duration: minutes * 60, kcal: kcal)
    }
}

@MainActor
struct HealthImporterTests {
    typealias S = HealthTestSupport

    // Une pesée par jour local (RG39) : la plus récente, et le jour suit le fuseau du profil.
    @Test func weighInsKeepLatestOfEachLocalDay() {
        let morning = try! Date("2026-12-07T06:00:00Z", strategy: .iso8601)
        let evening = try! Date("2026-12-07T20:00:00Z", strategy: .iso8601)
        // 22:30Z = 23 h 30 à Paris, encore le 7 ; 23:30Z = 0 h 30 à Paris, déjà le 8.
        let late = try! Date("2026-12-07T22:30:00Z", strategy: .iso8601)
        let nextDay = try! Date("2026-12-07T23:30:00Z", strategy: .iso8601) // 00:30 le 8 à Paris
        let inputs = HealthImporter.weighInInputs([
            HealthWeightSample(uuid: UUID(), date: evening, kg: 86.0),
            HealthWeightSample(uuid: UUID(), date: morning, kg: 87.0),
            HealthWeightSample(uuid: UUID(), date: late, kg: 85.987),
            HealthWeightSample(uuid: UUID(), date: nextDay, kg: 85.5),
        ], timeZone: S.paris)

        #expect(inputs.map(\.weighedOn.description) == ["2026-12-07", "2026-12-08"])
        #expect(inputs.map(\.weightKg) == [85.99, 85.5])
    }

    // RG10 : sans consentement actif, rien n'est lu dans Santé ni envoyé. Seule la liste des consentements est demandée.
    // La garde passe avant HealthKit : le test tourne sur le simulateur sans autorisation.
    @Test(arguments: [
        "[]",
        #"[{"id":"9a7c1d2e-4b3f-4c8a-8e1d-2f3a4b5c6d7e","textVersion":"2026-11-v1","grantedAt":"2026-11-27T09:20:00Z","withdrawnAt":"2026-11-28T10:00:00Z"}]"#,
    ])
    func withoutActiveConsentNothingIsRead(consentsJSON: String) async throws {
        let api = StubAPI(status: 200, json: consentsJSON)
        let client = api.client()
        let session = api.session()
        let importer = HealthImporter(
            healthKit: HealthKitService(),
            importService: HealthImportService(apiClient: client, sessionStore: session),
            consentService: HealthConsentService(apiClient: client, sessionStore: session)
        )

        await #expect(throws: AppError.conflict(reason: .healthConsentRequired)) {
            try await importer.run(since: nil, timeZone: S.paris)
        }
        #expect(api.requests.map { $0.url?.path() } == ["/appios/health-consents"])
        #expect(api.requests.first?.httpMethod == "GET")
    }

    @Test func workoutDurationIsRoundedToMinutes() {
        let inputs = HealthImporter.workoutInputs([
            HealthWorkoutSample(uuid: UUID(), typeName: "running", start: S.now, duration: 45 * 60 + 31, kcal: 512.345),
        ])
        #expect(inputs.first?.durationMin == 46)
        #expect(inputs.first?.kcal == 512.35)
    }
}

