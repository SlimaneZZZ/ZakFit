import Foundation
import Synchronization

#if DEBUG
// Faux dépôts du lot Profil, en mémoire, pour les tests et les aperçus. Ils suivent les règles de l'API
// utiles aux écrans : 409 sans consentement, une pesée par jour, 1 200 à 6 000 kcal, un objectif en cours par trio.

// Consentement partagé par les faux : le retrait se voit dans le profil de santé et les pesées.
final class FakeConsentFlag: Sendable {
    private let value: Mutex<Bool>

    init(isActive: Bool = true) {
        value = Mutex(isActive)
    }

    var isActive: Bool {
        get { value.withLock { $0 } }
        set { value.withLock { $0 = newValue } }
    }
}

final class FakeHealthProfileRepository: HealthProfileRepository {
    private let profile: Mutex<HealthProfile>
    private let consent: FakeConsentFlag
    private let updates = Mutex<[HealthProfileChanges]>([])

    init(profile: HealthProfile = .sample, consent: FakeConsentFlag = FakeConsentFlag()) {
        self.profile = Mutex(profile)
        self.consent = consent
    }

    var receivedUpdates: [HealthProfileChanges] { updates.withLock { $0 } }

    func fetchHealthProfile() async throws -> HealthProfile {
        guard consent.isActive else { throw AppError.conflict(reason: .healthConsentRequired) }
        return profile.withLock { $0 }
    }

    func updateHealthProfile(_ changes: HealthProfileChanges) async throws -> HealthProfile {
        guard consent.isActive else { throw AppError.conflict(reason: .healthConsentRequired) }
        if let height = changes.heightCm, !HealthBounds.heightCm.contains(height) {
            throw AppError.validation(reason: nil)
        }
        updates.withLock { $0.append(changes) }
        return profile.withLock { profile in
            if let value = changes.birthYear { profile.birthYear = value }
            if let value = changes.sex { profile.sex = value }
            if let value = changes.heightCm { profile.heightCm = value }
            if let value = changes.activityLevel { profile.activityLevel = value }
            if let value = changes.goalOrientation { profile.goalOrientation = value }
            if let diet = changes.diet {
                profile.meatPreference = diet.meatPreference
                profile.isVegetarian = diet.isVegetarian
                profile.isVegan = diet.isVegan
                profile.allergens = profile.allergens.filter { diet.allergenIDs.contains($0.id) }
            }
            profile.isComplete = profile.birthYear != nil && profile.sex != nil && profile.heightCm != nil
                && profile.activityLevel != nil && profile.goalOrientation != nil && profile.currentWeightKg != nil
            return profile
        }
    }
}

// Objectif calculé du faux : le profil de l'oracle (1994, homme, 180 cm, 86,4 kg, modéré, perte) → 2 440 kcal.
final class FakeCalorieGoalRepository: CalorieGoalRepository {
    private let goal: Mutex<CalorieGoal?>
    private let consent: FakeConsentFlag

    init(goal: CalorieGoal? = nil, consent: FakeConsentFlag = FakeConsentFlag()) {
        self.goal = Mutex(goal)
        self.consent = consent
    }

    func fetchCalorieGoal() async throws -> CalorieGoal? {
        goal.withLock { $0 }
    }

    func saveComputedGoal() async throws -> CalorieGoal {
        guard consent.isActive else { throw AppError.conflict(reason: .computedGoalUnavailable) }
        return goal.withLock { goal in
            goal = .sampleComputed
            return .sampleComputed
        }
    }

    func saveManualGoal(kcal: Int) async throws -> CalorieGoal {
        guard CalorieBounds.manualKcal.contains(kcal) else { throw AppError.validation(reason: nil) }
        let saved = CalorieGoal.manual(kcal: kcal)
        goal.withLock { $0 = saved }
        return saved
    }
}

final class FakeActivityGoalRepository: ActivityGoalRepository {
    private let goals: Mutex<[ActivityGoal]>
    private let clock: any Clock

    init(goals: [ActivityGoal] = ActivityGoal.samples, clock: any Clock = SystemClock()) {
        self.goals = Mutex(goals)
        self.clock = clock
    }

    private var today: LocalDate { LocalDate(clock.now(), in: .current) }

    func fetchActivityGoals() async throws -> [ActivityGoal] {
        goals.withLock { $0 }
    }

    func createActivityGoal(_ draft: ActivityGoalDraft) async throws -> ActivityGoal {
        guard draft.targetValue > 0, draft.period != .session || draft.metric == .kcal else {
            throw AppError.validation(reason: nil)
        }
        let today = self.today
        return try goals.withLock { goals in
            if goals.contains(where: { $0.isCurrent && $0.metric == draft.metric && $0.period == draft.period && $0.categoryID == draft.categoryID }) {
                throw AppError.conflict(reason: .activityGoalAlreadyCurrent)
            }
            let code = ActivityGoalCategory.samples.first { $0.id == draft.categoryID }?.code
            let goal = ActivityGoal(
                id: UUID(), metric: draft.metric, period: draft.period, categoryID: draft.categoryID,
                categoryCode: code, targetValue: draft.targetValue, validFrom: today, validTo: nil
            )
            goals.append(goal)
            return goal
        }
    }

    func updateActivityGoal(id: UUID, targetValue: Int) async throws -> ActivityGoal {
        guard targetValue > 0 else { throw AppError.validation(reason: nil) }
        return try goals.withLock { goals in
            guard let index = goals.firstIndex(where: { $0.id == id }) else { throw AppError.notFound }
            let old = goals[index]
            let goal = ActivityGoal(
                id: UUID(), metric: old.metric, period: old.period, categoryID: old.categoryID,
                categoryCode: old.categoryCode, targetValue: targetValue, validFrom: old.validFrom, validTo: nil
            )
            goals[index] = goal
            return goal
        }
    }

    func deleteActivityGoal(id: UUID) async throws {
        try goals.withLock { goals in
            guard let index = goals.firstIndex(where: { $0.id == id }) else { throw AppError.notFound }
            goals.remove(at: index)
        }
    }

    func fetchCategories() async throws -> [ActivityGoalCategory] {
        ActivityGoalCategory.samples
    }

    // Progression fictive : 63 % de chaque objectif.
    func fetchProgress() async throws -> [ActivityGoalProgress] {
        goals.withLock { goals in
            goals.map { goal in
                let achieved = Decimal(goal.targetValue * 63 / 100)
                return ActivityGoalProgress(goalID: goal.id, achieved: achieved, percent: 63, reached: false)
            }
        }
    }
}

final class FakeWeighInRepository: WeighInRepository {
    private struct State {
        var weighIns: [WeighIn]
        var created: [(day: LocalDate, healthUUID: UUID?, replaced: Bool)] = []
    }

    private let state: Mutex<State>
    private let consent: FakeConsentFlag

    init(weighIns: [WeighIn] = [], consent: FakeConsentFlag = FakeConsentFlag()) {
        state = Mutex(State(weighIns: weighIns))
        self.consent = consent
    }

    var weighIns: [WeighIn] { state.withLock { $0.weighIns } }
    var receivedHealthUUIDs: [UUID?] { state.withLock { $0.created.map(\.healthUUID) } }

    func fetchWeighIns(from: LocalDate, to: LocalDate) async throws -> [WeighIn] {
        guard consent.isActive else { throw AppError.conflict(reason: .healthConsentRequired) }
        return state.withLock { state in
            state.weighIns.filter { $0.weighedOn >= from && $0.weighedOn <= to }.sorted { $0.weighedOn > $1.weighedOn }
        }
    }

    func createWeighIn(day: LocalDate, weightKg: Decimal, healthUUID: UUID?, replaceExisting: Bool) async throws -> WeighIn {
        guard consent.isActive else { throw AppError.conflict(reason: .healthConsentRequired) }
        guard HealthBounds.weightKg.contains(weightKg) else { throw AppError.validation(reason: nil) }
        return try state.withLock { state in
            let weighIn = WeighIn(id: UUID(), weighedOn: day, weightKg: weightKg, source: .manual, healthUUID: healthUUID)
            if let index = state.weighIns.firstIndex(where: { $0.weighedOn == day }) {
                guard replaceExisting else { throw AppError.conflict(reason: .weighInDayTaken) }
                state.weighIns[index] = weighIn
                state.created.append((day, healthUUID, true))
            } else {
                state.weighIns.append(weighIn)
                state.created.append((day, healthUUID, false))
            }
            return weighIn
        }
    }
}

final class FakeReminderSettingsRepository: ReminderSettingsRepository {
    private let settings: Mutex<[ReminderSetting]>

    init(settings: [ReminderSetting] = ReminderKind.allCases.map { ReminderSetting(kind: $0, isEnabled: true, time: .defaultTime) }) {
        self.settings = Mutex(settings)
    }

    func fetchReminderSettings() async throws -> [ReminderSetting] {
        settings.withLock { $0 }
    }

    func updateReminderSetting(_ setting: ReminderSetting) async throws -> ReminderSetting {
        settings.withLock { settings in
            if let index = settings.firstIndex(where: { $0.kind == setting.kind }) {
                settings[index] = setting
            }
        }
        return setting
    }
}

extension HealthProfile {
    // Profil de l'oracle du jalon 3 : 1994, homme, 180 cm, 86,4 kg, modéré, perte.
    static let sample = HealthProfile(
        birthYear: 1994, sex: .male, heightCm: 180, activityLevel: .moderate, goalOrientation: .lose,
        meatPreference: .standard, isVegetarian: false, isVegan: false, allergens: [],
        currentWeightKg: Decimal(string: "86.4"), currentWeightOn: nil, isComplete: true
    )
}

extension CalorieGoal {
    // 2 440 kcal (REE 1 834 × 1,6 − 500, arrondi à la dizaine supérieure), macros ANSES de l'API.
    static let sampleComputed = CalorieGoal(
        mode: .computed, manualKcal: nil, effectiveKcal: 2440,
        computation: CalorieComputation(
            restingKcal: 1834, pal: Decimal(string: "1.6")!, totalKcal: 2934,
            orientationAdjustmentKcal: -500, floorApplied: false, ceilingApplied: false
        ),
        proteinG: 92, carbsG: 293, fatG: 100, warnings: []
    )

    static func manual(kcal: Int) -> CalorieGoal {
        CalorieGoal(
            mode: .manual, manualKcal: kcal, effectiveKcal: kcal, computation: nil,
            proteinG: kcal * 15 / 400, carbsG: kcal * 48 / 400, fatG: kcal * 37 / 900, warnings: []
        )
    }
}

extension ActivityGoalCategory {
    static let samples: [ActivityGoalCategory] = [
        ActivityGoalCategory(id: UUID(uuidString: "0B1C2D3E-0000-4000-8000-000000000001")!, code: "cardio", name: LocalizedName(fr: "Cardio", en: "Cardio")),
        ActivityGoalCategory(id: UUID(uuidString: "0B1C2D3E-0000-4000-8000-000000000002")!, code: "strength", name: LocalizedName(fr: "Musculation", en: "Strength")),
        ActivityGoalCategory(id: UUID(uuidString: "0B1C2D3E-0000-4000-8000-000000000003")!, code: "flexibility", name: LocalizedName(fr: "Souplesse", en: "Flexibility")),
    ]
}

extension ActivityGoal {
    static let samples: [ActivityGoal] = [
        ActivityGoal(
            id: UUID(uuidString: "6A7B8C9D-0000-4000-8000-000000000001")!, metric: .minutes, period: .week,
            categoryID: nil, categoryCode: nil, targetValue: 150, validFrom: LocalDate(year: 2026, month: 12, day: 1)!, validTo: nil
        ),
        ActivityGoal(
            id: UUID(uuidString: "6A7B8C9D-0000-4000-8000-000000000002")!, metric: .sessions, period: .week,
            categoryID: nil, categoryCode: nil, targetValue: 3, validFrom: LocalDate(year: 2026, month: 12, day: 1)!, validTo: nil
        ),
    ]
}

extension WeighIn {
    // Cinq pesées d'une semaine sur l'autre, la dernière à 86,4 kg.
    static func samples(today: LocalDate) -> [WeighIn] {
        let weights = ["86.4", "86.9", "87.3", "87.6", "88.0"]
        return weights.enumerated().map { index, weight in
            WeighIn(
                id: UUID(), weighedOn: today.adding(days: -7 * index), weightKg: Decimal(string: weight)!,
                source: index == 0 ? .health : .manual, healthUUID: index == 0 ? UUID() : nil
            )
        }
    }
}
#endif
