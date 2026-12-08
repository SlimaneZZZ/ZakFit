import Foundation
import Testing
@testable import ZakFit

// Import Santé par les faux : FakeHealthService (Santé) et FakeHealthImportRepository (règles de l'API).
@MainActor
enum HealthTestSupport {
    static let now = try! Date("2026-12-08T17:00:00Z", strategy: .iso8601)
    static let day: TimeInterval = 24 * 3600
    static let paris = TimeZone(identifier: "Europe/Paris")!

    static func consents(active: Bool) -> FakeHealthConsentRepository {
        FakeHealthConsentRepository(consents: active
            ? [HealthConsent(id: UUID(), textVersion: HealthConsent.currentTextVersion, grantedAt: now - 40 * day, withdrawnAt: nil)]
            : [HealthConsent(id: UUID(), textVersion: HealthConsent.currentTextVersion, grantedAt: now - 40 * day, withdrawnAt: now - day)])
    }

    static func importer(
        reader: FakeHealthService,
        repository: FakeHealthImportRepository = FakeHealthImportRepository(),
        consentActive: Bool = true
    ) -> HealthImporter {
        HealthImporter(reader: reader, repository: repository, consentRepository: consents(active: consentActive), clock: FixedClock(instant: now))
    }

    static func profile(consent: Bool) -> UserProfile {
        let sample = UserProfile.sample
        return UserProfile(
            id: sample.id, firstName: sample.firstName, lastName: sample.lastName, email: sample.email,
            role: sample.role, status: sample.status, timeZone: "Europe/Paris",
            healthConsentActive: consent, calorieGoalDefined: true
        )
    }

    static func session(consent: Bool = true) -> SessionStore {
        let tokenStore = InMemoryTokenStore(token: "jwt")
        return SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(),
            initialState: .signedIn(profile(consent: consent))
        )
    }

    static func workout(_ type: String, daysAgo: Double, minutes: Double = 45, kcal: Double? = 400, uuid: UUID = UUID()) -> HealthWorkoutSample {
        HealthWorkoutSample(uuid: uuid, typeName: type, start: now - daysAgo * day, duration: minutes * 60, kcal: kcal)
    }
}

@MainActor
struct HealthImporterTests {
    typealias S = HealthTestSupport

    @Test func firstImportReadsThirtyDaysAndSendsEverything() async throws {
        let reader = FakeHealthService(
            workouts: [S.workout("running", daysAgo: 2), S.workout("yoga", daysAgo: 1, kcal: nil), S.workout("running", daysAgo: 40)],
            weights: [HealthWeightSample(uuid: UUID(), date: S.now - S.day, kg: 86.4)],
            energyDays: [HealthEnergyDay(day: LocalDate(S.now, in: S.paris), kcal: 321.456)]
        )
        let repository = FakeHealthImportRepository()
        let outcome = try await S.importer(reader: reader, repository: repository).run(since: nil, timeZone: S.paris)

        // La séance d'il y a 40 jours est hors fenêtre.
        #expect(outcome.summary.workouts.received == 2)
        #expect(outcome.summary.workouts.imported == 2)
        #expect(outcome.summary.weighIns.imported == 1)
        #expect(outcome.summary.activeEnergy.imported == 1)
        #expect(repository.energyBatches.first?.first?.kcal == 321.46)
        let window = try #require(reader.readWindows.first)
        #expect(window.lowerBound == S.now - 30 * S.day)
        #expect(window.upperBound == S.now)
        // Fenêtre suivante : un jour avant la fin de celle-ci, en mémoire seulement.
        #expect(outcome.nextStart == S.now - S.day)
    }

    // Oracle : un lot répété donne skippedDuplicates égal au nombre reçu.
    @Test func repeatedBatchIsAllDuplicates() async throws {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 2), S.workout("cycling", daysAgo: 3), S.workout("yoga", daysAgo: 4)])
        let repository = FakeHealthImportRepository()
        let importer = S.importer(reader: reader, repository: repository)
        _ = try await importer.run(since: nil, timeZone: S.paris)
        let second = try await importer.run(since: nil, timeZone: S.paris)

        #expect(second.summary.workouts.received == 3)
        #expect(second.summary.workouts.skippedDuplicates == second.summary.workouts.received)
        #expect(second.summary.workouts.imported == 0)
    }

    // Oracle : une séance écrite par ZakFit (UUID porté par une saisie) est écartée par l'API.
    @Test func workoutWrittenByZakFitIsOwnSource() async throws {
        let written = UUID()
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1, uuid: written)])
        let repository = FakeHealthImportRepository(ownUUIDs: [written])
        let outcome = try await S.importer(reader: reader, repository: repository).run(since: nil, timeZone: S.paris)

        #expect(outcome.summary.workouts.skippedOwnSource == 1)
        #expect(outcome.summary.workouts.imported == 0)
    }

    // Oracle : `golf` n'a pas d'équivalent (table Q1).
    @Test func golfIsUnmapped() async throws {
        let reader = FakeHealthService(workouts: [S.workout("golf", daysAgo: 1), S.workout("running", daysAgo: 1)])
        let outcome = try await S.importer(reader: reader).run(since: nil, timeZone: S.paris)

        #expect(outcome.summary.workouts.skippedUnmapped == 1)
        #expect(outcome.summary.workouts.imported == 1)
        #expect(outcome.summary.workouts.received == 2)
    }

    // Oracle : sans consentement actif, 409 et aucun appel HealthKit.
    @Test func withoutConsentNothingIsReadAndConflictIsThrown() async throws {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let repository = FakeHealthImportRepository(consentActive: false)
        await #expect(throws: AppError.conflict(reason: .healthConsentRequired)) {
            try await S.importer(reader: reader, repository: repository, consentActive: false).run(since: nil, timeZone: S.paris)
        }
        #expect(reader.callCount == 0)
        #expect(repository.workoutBatches.isEmpty)
    }

    // Consentement retiré entre la vérification et l'envoi : l'API répond 409, l'erreur remonte.
    @Test func conflictFromAPIIsRethrown() async throws {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let repository = FakeHealthImportRepository(consentActive: false)
        await #expect(throws: AppError.conflict(reason: .healthConsentRequired)) {
            try await S.importer(reader: reader, repository: repository, consentActive: true).run(since: nil, timeZone: S.paris)
        }
    }

    @Test func batchesHoldAtMostFiveHundredWorkouts() async throws {
        let workouts = (0..<1_201).map { index in
            S.workout("running", daysAgo: Double(index) / 100)
        }
        let repository = FakeHealthImportRepository()
        let outcome = try await S.importer(reader: FakeHealthService(workouts: workouts), repository: repository)
            .run(since: nil, timeZone: S.paris)

        #expect(repository.workoutBatches.map(\.count) == [500, 500, 201])
        #expect(outcome.summary.workouts.received == 1_201)
        #expect(outcome.summary.workouts.imported == 1_201)
    }

    @Test func emptyReadSendsNothing() async throws {
        let repository = FakeHealthImportRepository()
        let outcome = try await S.importer(reader: FakeHealthService(), repository: repository).run(since: nil, timeZone: S.paris)
        #expect(repository.workoutBatches.isEmpty)
        #expect(repository.weighInBatches.isEmpty)
        #expect(repository.energyBatches.isEmpty)
        #expect(outcome.summary == HealthImportSummary())
    }

    @Test func nextImportStartsFromTheGivenDate() async throws {
        let reader = FakeHealthService()
        let since = S.now - 2 * S.day
        _ = try await S.importer(reader: reader).run(since: since, timeZone: S.paris)
        #expect(reader.readWindows.first?.lowerBound == since)
    }

    @Test func notRequestedAuthorizationStopsBeforeReading() async throws {
        let reader = FakeHealthService(authorization: .notRequested, workouts: [S.workout("running", daysAgo: 1)])
        await #expect(throws: HealthImportError.notAuthorized) {
            try await S.importer(reader: reader).run(since: nil, timeZone: S.paris)
        }
        #expect(reader.readWindows.isEmpty)
    }

    @Test func unavailableHealthStopsBeforeReading() async throws {
        let reader = FakeHealthService(isAvailable: false)
        await #expect(throws: HealthImportError.unavailable) {
            try await S.importer(reader: reader).run(since: nil, timeZone: S.paris)
        }
        #expect(reader.callCount == 0)
    }

    @Test func readFailureIsReported() async throws {
        let reader = FakeHealthService()
        reader.setReadFailure(true)
        await #expect(throws: HealthImportError.readFailed) {
            try await S.importer(reader: reader).run(since: nil, timeZone: S.paris)
        }
    }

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

    @Test func workoutDurationIsRoundedToMinutes() {
        let inputs = HealthImporter.workoutInputs([
            HealthWorkoutSample(uuid: UUID(), typeName: "running", start: S.now, duration: 45 * 60 + 31, kcal: 512.345),
        ])
        #expect(inputs.first?.durationMin == 46)
        #expect(inputs.first?.kcal == 512.35)
    }
}

@MainActor
struct HealthImportStoreTests {
    typealias S = HealthTestSupport

    @Test func storeKeepsSummaryAndWindowInMemory() async throws {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1), S.workout("golf", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))
        let session = S.session()

        await store.importNow(session: session)
        #expect(store.lastSummary?.workouts.imported == 1)
        #expect(store.lastSummary?.workouts.skippedUnmapped == 1)
        #expect(store.lastImportAt == S.now)

        await store.importNow(session: session)
        // Deuxième import : fenêtre reprise un jour avant la fin du premier.
        #expect(reader.readWindows.last?.lowerBound == S.now - S.day)
        #expect(store.lastSummary?.workouts.skippedDuplicates == 1)
    }

    @Test func conflictIsShownWithoutReadingHealth() async throws {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader, consentActive: false))

        await store.importNow(session: S.session(consent: false))
        #expect(store.appError == .conflict(reason: .healthConsentRequired))
        #expect(store.lastSummary == nil)
        #expect(reader.callCount == 0)
    }

    @Test func automaticImportNeedsConsentInProfile() async throws {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))

        await store.importAutomatically(session: S.session(consent: false))
        #expect(reader.callCount == 0)
        #expect(store.lastSummary == nil)
    }

    @Test func automaticImportNeedsAuthorizationAlreadyRequested() async throws {
        let reader = FakeHealthService(authorization: .notRequested, workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))

        await store.importAutomatically(session: S.session())
        #expect(reader.readWindows.isEmpty)
        #expect(store.lastSummary == nil)
        #expect(store.healthError == nil)
    }

    @Test func automaticImportRunsWhenEverythingIsReady() async throws {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let store = HealthImportStore(importer: S.importer(reader: reader))

        await store.importAutomatically(session: S.session())
        #expect(store.lastSummary?.workouts.imported == 1)
    }

    // 401 pendant l'import : la session se ferme, pas de bandeau.
    @Test func unauthorizedEndsSession() async throws {
        let reader = FakeHealthService(workouts: [S.workout("running", daysAgo: 1)])
        let repository = FakeHealthImportRepository(failure: .unauthorized)
        let store = HealthImportStore(importer: S.importer(reader: reader, repository: repository))
        let session = S.session()

        await store.importNow(session: session)
        #expect(store.appError == nil)
        #expect(session.state == .signedOut(.logIn(notice: .sessionExpired)))
    }
}
