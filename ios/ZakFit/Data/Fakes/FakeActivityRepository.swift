import Foundation
import Synchronization

#if DEBUG
// Référentiel réduit, aux valeurs de l'API (Compendium 2024).
enum FakeActivityCatalog {
    static let cardioID = UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!
    static let strengthID = UUID(uuidString: "A1000000-0000-4000-8000-000000000002")!
    static let walkingID = UUID(uuidString: "A1000000-0000-4000-8000-000000000003")!

    static let running = ActivityType(
        id: UUID(uuidString: "B2000000-0000-4000-8000-000000000001")!,
        compendiumCode: "12050",
        name: LocalizedName(fr: "Course modérée (~10 km/h)", en: "Running, moderate (~10 km/h)"),
        met: Decimal(string: "9.3")!,
        difficulty: .hard,
        categoryID: cardioID
    )
    static let cycling = ActivityType(
        id: UUID(uuidString: "B2000000-0000-4000-8000-000000000002")!,
        compendiumCode: "01010",
        name: LocalizedName(fr: "Vélo loisir", en: "Leisure cycling"),
        met: Decimal(string: "4")!,
        difficulty: .moderate,
        categoryID: cardioID
    )
    static let strength = ActivityType(
        id: UUID(uuidString: "B2000000-0000-4000-8000-000000000003")!,
        compendiumCode: "02054",
        name: LocalizedName(fr: "Musculation", en: "Strength training"),
        met: Decimal(string: "3.5")!,
        difficulty: .moderate,
        categoryID: strengthID
    )
    static let walking = ActivityType(
        id: UUID(uuidString: "B2000000-0000-4000-8000-000000000004")!,
        compendiumCode: "17190",
        name: LocalizedName(fr: "Marche modérée", en: "Walking, moderate pace"),
        met: Decimal(string: "3.5")!,
        difficulty: .moderate,
        categoryID: walkingID
    )

    static let categories: [ActivityCategory] = [
        ActivityCategory(id: cardioID, code: "cardio", name: LocalizedName(fr: "Cardio", en: "Cardio"), types: [running, cycling]),
        ActivityCategory(id: walkingID, code: "walking", name: LocalizedName(fr: "Marche", en: "Walking"), types: [walking]),
        ActivityCategory(id: strengthID, code: "strength", name: LocalizedName(fr: "Musculation", en: "Strength"), types: [strength]),
    ]
}

// Faux dépôt des séances, en mémoire. Il applique les règles de l'API utiles aux écrans :
// durée de 1 à 600 min et pas de date future (RG30), kcal de 0 à 5 000 et estimation par MET net (RG31),
// filtres, tris et pages (RG32), suppression d'une importée = ignorée (RG33).
final class FakeActivityRepository: ActivityRepository {
    private struct State {
        var activities: [Activity]
        var hasConsent: Bool
        var weightKg: Decimal?
        var failure: AppError?
        var queries: [ActivityQuery] = []
        var createdDrafts: [ActivityDraft] = []
        var changes: [ActivityChanges] = []
        var links: [(activityID: UUID, healthUUID: UUID)] = []
        var estimateCallCount = 0
        var deleteCallCount = 0
    }

    private let state: Mutex<State>
    private let clock: any Clock
    private let timeZone: TimeZone
    private let catalog: [ActivityCategory]

    // Sans `activities`, trois séances : aujourd'hui (Santé), il y a 2 jours et il y a 4 jours.
    init(
        clock: any Clock = SystemClock(),
        timeZone: TimeZone = TimeZone(identifier: "Europe/Paris")!,
        activities: [Activity]? = nil,
        hasConsent: Bool = true,
        weightKg: Decimal? = Decimal(string: "86.4"),
        failure: AppError? = nil,
        catalog: [ActivityCategory] = FakeActivityCatalog.categories
    ) {
        self.clock = clock
        self.timeZone = timeZone
        self.catalog = catalog
        let seeded = activities ?? Self.sample(now: clock.now(), timeZone: timeZone)
        state = Mutex(State(activities: seeded, hasConsent: hasConsent, weightKg: weightKg, failure: failure))
    }

    var queries: [ActivityQuery] { state.withLock { $0.queries } }
    var createdDrafts: [ActivityDraft] { state.withLock { $0.createdDrafts } }
    var changes: [ActivityChanges] { state.withLock { $0.changes } }
    var links: [(activityID: UUID, healthUUID: UUID)] { state.withLock { $0.links } }
    var estimateCallCount: Int { state.withLock { $0.estimateCallCount } }
    var deleteCallCount: Int { state.withLock { $0.deleteCallCount } }
    var storedActivities: [Activity] { state.withLock { $0.activities } }

    func setFailure(_ failure: AppError?) {
        state.withLock { $0.failure = failure }
    }

    func categories() async throws -> [ActivityCategory] {
        try state.withLock { state in
            if let failure = state.failure { throw failure }
            return catalog
        }
    }

    func activities(_ query: ActivityQuery) async throws -> Page<Activity> {
        try state.withLock { state in
            state.queries.append(query)
            if let failure = state.failure { throw failure }
            var items = state.activities.filter { activity in
                if let categoryID = query.categoryID, activity.categoryID != categoryID { return false }
                if let minDuration = query.minDuration, activity.durationMin < minDuration { return false }
                if let from = query.from, activity.performedOn < from { return false }
                if let to = query.to, activity.performedOn > to { return false }
                return true
            }
            switch query.sort {
            case .dateDesc: items.sort { $0.performedAt > $1.performedAt }
            case .dateAsc: items.sort { $0.performedAt < $1.performedAt }
            case .type: items.sort { ($0.typeName.fr, $1.performedAt) < ($1.typeName.fr, $0.performedAt) }
            case .duration: items.sort { ($0.durationMin, $0.performedAt) > ($1.durationMin, $1.performedAt) }
            }
            let start = min((query.page - 1) * query.per, items.count)
            let end = min(start + query.per, items.count)
            return Page(items: Array(items[start..<end]), page: query.page, per: query.per, total: items.count)
        }
    }

    func estimate(typeID: UUID, durationMin: Int) async throws -> ActivityEstimate {
        try state.withLock { state in
            state.estimateCallCount += 1
            if let failure = state.failure { throw failure }
            guard (1...600).contains(durationMin) else { throw AppError.validation(reason: nil) }
            guard let type = catalog.type(id: typeID) else { throw AppError.notFound }
            let (kcal, _, weight, reason) = Self.estimation(type: type, durationMin: durationMin, state: state)
            return ActivityEstimate(
                kcal: kcal, met: type.met, weightKg: weight, durationMin: durationMin,
                unavailableReason: reason, outsideFormulaAgeRange: false
            )
        }
    }

    func createActivity(_ draft: ActivityDraft) async throws -> Activity {
        let now = clock.now()
        return try state.withLock { state in
            if let failure = state.failure { throw failure }
            try Self.check(durationMin: draft.durationMin, performedAt: draft.performedAt, kcal: draft.kcal, now: now)
            guard let type = catalog.type(id: draft.typeID) else { throw AppError.notFound }
            state.createdDrafts.append(draft)
            let kcal: Decimal?
            let status: KcalStatus
            if let entered = draft.kcal {
                (kcal, status) = (entered, .entered)
            } else {
                let outcome = Self.estimation(type: type, durationMin: draft.durationMin, state: state)
                (kcal, status) = (outcome.kcal, outcome.status)
            }
            let activity = Self.make(
                type: type, performedAt: draft.performedAt, durationMin: draft.durationMin,
                kcal: kcal, status: status, source: .manual, timeZone: timeZone
            )
            state.activities.append(activity)
            return activity
        }
    }

    func updateActivity(id: UUID, _ changes: ActivityChanges) async throws -> Activity {
        let now = clock.now()
        return try state.withLock { state in
            if let failure = state.failure { throw failure }
            guard let index = state.activities.firstIndex(where: { $0.id == id }) else { throw AppError.notFound }
            guard !changes.isEmpty else { throw AppError.validation(reason: nil) }
            state.changes.append(changes)
            let old = state.activities[index]
            let typeID = changes.typeID ?? old.typeID
            guard let type = catalog.type(id: typeID) else { throw AppError.notFound }
            let duration = changes.durationMin ?? old.durationMin
            let performedAt = changes.performedAt ?? old.performedAt
            var kcal = old.kcal
            var status = old.kcalStatus
            if case .entered(let value) = changes.kcal {
                (kcal, status) = (value, .entered)
            }
            try Self.check(durationMin: duration, performedAt: performedAt, kcal: kcal, now: now)
            let reestimate = changes.kcal == .reestimate
                || (changes.kcal == .unchanged && old.kcalStatus == .estimated && (typeID != old.typeID || duration != old.durationMin))
            if reestimate {
                let outcome = Self.estimation(type: type, durationMin: duration, state: state)
                (kcal, status) = (outcome.kcal, outcome.status)
            }
            let updated = Activity(
                id: old.id, performedAt: performedAt, performedOn: LocalDate(performedAt, in: timeZone),
                durationMin: duration, kcal: kcal, kcalStatus: status, source: old.source, healthUUID: old.healthUUID,
                typeID: type.id, typeName: type.name, categoryID: type.categoryID,
                categoryCode: catalog.category(id: type.categoryID)?.code ?? ""
            )
            state.activities[index] = updated
            return updated
        }
    }

    func linkHealthWorkout(activityID: UUID, healthUUID: UUID) async throws -> Activity {
        try state.withLock { state in
            if let failure = state.failure { throw failure }
            guard let index = state.activities.firstIndex(where: { $0.id == activityID }) else { throw AppError.notFound }
            state.links.append((activityID, healthUUID))
            let old = state.activities[index]
            let linked = Activity(
                id: old.id, performedAt: old.performedAt, performedOn: old.performedOn, durationMin: old.durationMin,
                kcal: old.kcal, kcalStatus: old.kcalStatus, source: old.source, healthUUID: healthUUID,
                typeID: old.typeID, typeName: old.typeName, categoryID: old.categoryID, categoryCode: old.categoryCode
            )
            state.activities[index] = linked
            return linked
        }
    }

    func deleteActivity(id: UUID) async throws {
        try state.withLock { state in
            state.deleteCallCount += 1
            if let failure = state.failure { throw failure }
            guard let index = state.activities.firstIndex(where: { $0.id == id }) else { throw AppError.notFound }
            // Saisie : supprimée ; importée : ignorée, donc plus jamais renvoyée. Dans les deux cas, elle quitte la liste.
            state.activities.remove(at: index)
        }
    }

    // MARK: - Règles de l'API

    private static func check(durationMin: Int, performedAt: Date, kcal: Decimal?, now: Date) throws {
        guard (1...600).contains(durationMin), performedAt <= now else { throw AppError.validation(reason: nil) }
        if let kcal, kcal < 0 || kcal > 5000 { throw AppError.validation(reason: nil) }
    }

    // (MET − 1) × poids × heures, arrondi à 2 décimales et borné à 5 000 (02-formules §6).
    private static func estimation(type: ActivityType, durationMin: Int, state: State)
        -> (kcal: Decimal?, status: KcalStatus, weightKg: Decimal?, reason: EstimateUnavailableReason?) {
        guard state.hasConsent else { return (nil, .unknown, nil, .noConsent) }
        guard let weight = state.weightKg else { return (nil, .unknown, nil, .noWeight) }
        let kcal = ((type.met - 1) * weight * Decimal(durationMin) / 60).rounded(scale: 2)
        return (min(kcal, 5000), .estimated, weight, nil)
    }

    static func make(
        id: UUID = UUID(),
        type: ActivityType,
        performedAt: Date,
        durationMin: Int,
        kcal: Decimal?,
        status: KcalStatus,
        source: ActivitySource,
        healthUUID: UUID? = nil,
        timeZone: TimeZone = TimeZone(identifier: "Europe/Paris")!
    ) -> Activity {
        Activity(
            id: id,
            performedAt: performedAt,
            performedOn: LocalDate(performedAt, in: timeZone),
            durationMin: durationMin,
            kcal: kcal,
            kcalStatus: status,
            source: source,
            healthUUID: source == .health ? (healthUUID ?? UUID()) : healthUUID,
            typeID: type.id,
            typeName: type.name,
            categoryID: type.categoryID,
            categoryCode: FakeActivityCatalog.categories.category(id: type.categoryID)?.code ?? ""
        )
    }

    private static func sample(now: Date, timeZone: TimeZone) -> [Activity] {
        let hour: TimeInterval = 3600
        return [
            make(type: FakeActivityCatalog.running, performedAt: now - 2 * hour, durationMin: 45,
                 kcal: 520, status: .entered, source: .health, timeZone: timeZone),
            make(type: FakeActivityCatalog.strength, performedAt: now - 50 * hour, durationMin: 50,
                 kcal: 180, status: .estimated, source: .manual, timeZone: timeZone),
            make(type: FakeActivityCatalog.walking, performedAt: now - 98 * hour, durationMin: 30,
                 kcal: Decimal(string: "164.16"), status: .estimated, source: .manual, timeZone: timeZone),
        ]
    }
}
#endif
