import Foundation
import Testing
@testable import ZakFit

@MainActor
struct HealthImportServiceTests {
    private func service(_ api: StubAPI) -> HealthImportService {
        HealthImportService(apiClient: api.client(keychain: StubAPI.keychain(token: "jwt")), sessionStore: api.session())
    }

    @Test func importWorkoutsSendsBatchAndDecodesResult() async throws {
        let json = """
        {"received":3,"imported":1,"skippedDuplicates":0,"skippedIgnored":0,"skippedOwnSource":1,"skippedUnmapped":1,\
        "rejected":[]}
        """
        let api = StubAPI(status: 200, json: json)
        let uuid = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        let start = Date(timeIntervalSince1970: 1_765_000_000)
        let result = try await service(api).importWorkouts([
            HealthWorkoutInput(healthUUID: uuid, healthWorkoutType: "golf", performedAt: start, durationMin: 45, kcal: nil),
        ])

        #expect(result.received == 3)
        #expect(result.skippedOwnSource == 1)
        #expect(result.skippedUnmapped == 1)
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/appios/activities/import")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt")
        let body = try request.jsonBody()
        let workouts = try #require(body["workouts"] as? [[String: Any]])
        #expect(workouts.count == 1)
        #expect(workouts[0]["healthUUID"] as? String == uuid.uuidString)
        #expect(workouts[0]["healthWorkoutType"] as? String == "golf")
        #expect(workouts[0]["durationMin"] as? Int == 45)
        #expect(workouts[0]["performedAt"] as? String == "2025-12-06T05:46:40Z")
        // kcal absent : l'API l'estime.
        #expect(workouts[0]["kcal"] == nil)
    }

    @Test func importWeighInsSendsLocalDay() async throws {
        let json = """
        {"received":1,"imported":1,"updated":0,"skippedDuplicates":0,"skippedIgnored":0,"skippedManualSameDay":0,\
        "skippedOwnSource":0,"rejected":[]}
        """
        let api = StubAPI(status: 200, json: json)
        let day = try #require(LocalDate("2026-12-07"))
        let result = try await service(api).importWeighIns([HealthWeighInInput(healthUUID: UUID(), weighedOn: day, weightKg: 86.4)])

        #expect(result.imported == 1)
        let request = try #require(api.requests.first)
        #expect(request.url?.path() == "/appios/weigh-ins/import")
        let items = try #require(try request.jsonBody()["weighIns"] as? [[String: Any]])
        #expect(items[0]["weighedOn"] as? String == "2026-12-07")
        #expect(items[0]["weightKg"] as? Double == 86.4)
    }

    @Test func importActiveEnergyUsesItsRoute() async throws {
        let api = StubAPI(status: 200, json: #"{"received":2,"imported":1,"updated":1,"rejected":[]}"#)
        let day = try #require(LocalDate("2026-12-07"))
        let result = try await service(api).importActiveEnergy([
            ActiveEnergyDayInput(day: day, kcal: 512.5),
            ActiveEnergyDayInput(day: day.adding(days: 1), kcal: 100),
        ])

        #expect(result.updated == 1)
        let request = try #require(api.requests.first)
        #expect(request.url?.path() == "/appios/active-energy-days/import")
        let days = try #require(try request.jsonBody()["days"] as? [[String: Any]])
        #expect(days.count == 2)
        #expect(days[0]["day"] as? String == "2026-12-07")
    }

    // Sans consentement actif, les 3 routes répondent 409.
    @Test func conflictMeansConsentRequired() async throws {
        let api = StubAPI(status: 409, json: Fixtures.errorJSON("Cette action demande un consentement santé actif."))
        await #expect(throws: AppError.conflict(reason: .healthConsentRequired)) {
            try await service(api).importWorkouts([
                HealthWorkoutInput(healthUUID: UUID(), healthWorkoutType: "running", performedAt: .now, durationMin: 30, kcal: 300),
            ])
        }
        await #expect(throws: AppError.conflict(reason: .healthConsentRequired)) {
            try await service(api).importWeighIns([HealthWeighInInput(healthUUID: UUID(), weighedOn: LocalDate(.now, in: .current), weightKg: 80)])
        }
        await #expect(throws: AppError.conflict(reason: .healthConsentRequired)) {
            try await service(api).importActiveEnergy([ActiveEnergyDayInput(day: LocalDate(.now, in: .current), kcal: 80)])
        }
    }

    @Test func rejectedItemsAreDecoded() async throws {
        let json = """
        {"received":1,"imported":0,"skippedDuplicates":0,"skippedIgnored":0,"skippedOwnSource":0,"skippedUnmapped":0,\
        "rejected":[{"reference":"abc","reason":"La durée doit être comprise entre 1 et 600 minutes."}]}
        """
        let api = StubAPI(status: 200, json: json)
        let result = try await service(api).importWorkouts([
            HealthWorkoutInput(healthUUID: UUID(), healthWorkoutType: "running", performedAt: .now, durationMin: 0, kcal: nil),
        ])
        #expect(result.rejected == [ImportRejection(reference: "abc", reason: "La durée doit être comprise entre 1 et 600 minutes.")])
    }
}
