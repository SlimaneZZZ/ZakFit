import Foundation

// DTO du lot Profil (jalon 3) : profil de santé, objectifs, pesées, rappels, compte, retrait du consentement.

// MARK: - Profil de santé

struct HealthProfileResponse: Decodable, Sendable {
    let birthYear: Int?
    let sex: Sex?
    let heightCm: Int?
    let activityLevel: ActivityLevel?
    let goalOrientation: GoalOrientation?
    let meatPreference: MeatPreference?
    let isVegetarian: Bool
    let isVegan: Bool
    let allergens: [AllergenResponse]
    let currentWeightKg: Decimal?
    let currentWeightOn: LocalDate?
    let isComplete: Bool

    var profile: HealthProfile {
        HealthProfile(
            birthYear: birthYear,
            sex: sex,
            heightCm: heightCm,
            activityLevel: activityLevel,
            goalOrientation: goalOrientation,
            meatPreference: meatPreference,
            isVegetarian: isVegetarian,
            isVegan: isVegan,
            allergens: allergens.map(\.allergen),
            currentWeightKg: currentWeightKg,
            currentWeightOn: currentWeightOn,
            isComplete: isComplete
        )
    }
}

// Corps de PATCH /appios/health-profile : un champ absent reste inchangé, null efface (préférence de viande).
struct UpdateHealthProfileRequest: Encodable, Sendable {
    let changes: HealthProfileChanges

    private enum CodingKeys: String, CodingKey {
        case birthYear, sex, heightCm, activityLevel, goalOrientation, meatPreference, isVegetarian, isVegan, allergenIDs
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(changes.birthYear, forKey: .birthYear)
        try container.encodeIfPresent(changes.sex, forKey: .sex)
        try container.encodeIfPresent(changes.heightCm, forKey: .heightCm)
        try container.encodeIfPresent(changes.activityLevel, forKey: .activityLevel)
        try container.encodeIfPresent(changes.goalOrientation, forKey: .goalOrientation)
        if let diet = changes.diet {
            // null explicite : un régime végétarien n'a pas de préférence de viande (RG16).
            try container.encode(diet.meatPreference, forKey: .meatPreference)
            try container.encode(diet.isVegetarian, forKey: .isVegetarian)
            try container.encode(diet.isVegan, forKey: .isVegan)
            try container.encode(diet.allergenIDs.map { $0.uuidString.lowercased() }, forKey: .allergenIDs)
        }
    }
}

// MARK: - Objectif calorique

struct CalorieGoalResponse: Decodable, Sendable {
    struct Computation: Decodable, Sendable {
        let restingKcal: Int
        let pal: Decimal
        let totalKcal: Int
        let orientationAdjustmentKcal: Int
        let floorApplied: Bool
        let ceilingApplied: Bool
    }

    let mode: CalorieGoalMode
    let manualKcal: Int?
    let effectiveKcal: Int
    let computation: Computation?
    let proteinGTarget: Int
    let carbsGTarget: Int
    let fatGTarget: Int
    let warnings: [String]

    var goal: CalorieGoal {
        CalorieGoal(
            mode: mode,
            manualKcal: manualKcal,
            effectiveKcal: effectiveKcal,
            computation: computation.map {
                CalorieComputation(
                    restingKcal: $0.restingKcal,
                    pal: $0.pal,
                    totalKcal: $0.totalKcal,
                    orientationAdjustmentKcal: $0.orientationAdjustmentKcal,
                    floorApplied: $0.floorApplied,
                    ceilingApplied: $0.ceilingApplied
                )
            },
            proteinG: proteinGTarget,
            carbsG: carbsGTarget,
            fatG: fatGTarget,
            // Un avertissement inconnu de cette version de l'app est ignoré.
            warnings: warnings.compactMap(CalorieGoalWarning.init(rawValue:))
        )
    }
}

// Corps de PUT /appios/calorie-goal. Macros par défaut (repères ANSES) : macrosCustom à false.
struct SaveCalorieGoalRequest: Encodable, Sendable {
    let mode: CalorieGoalMode
    let manualKcal: Int?
    let macrosCustom: Bool

    private enum CodingKeys: String, CodingKey {
        case mode, manualKcal, macrosCustom
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mode, forKey: .mode)
        try container.encodeIfPresent(manualKcal, forKey: .manualKcal)
        try container.encode(macrosCustom, forKey: .macrosCustom)
    }
}

// MARK: - Objectifs d'activité

struct ActivityGoalResponse: Decodable, Sendable {
    let id: UUID
    let metric: GoalMetric
    let period: GoalPeriod
    let activityCategoryID: UUID?
    let activityCategoryCode: String?
    let targetValue: Int
    let validFrom: LocalDate
    let validTo: LocalDate?

    var goal: ActivityGoal {
        ActivityGoal(
            id: id,
            metric: metric,
            period: period,
            categoryID: activityCategoryID,
            categoryCode: activityCategoryCode,
            targetValue: targetValue,
            validFrom: validFrom,
            validTo: validTo
        )
    }
}

struct CreateActivityGoalRequest: Encodable, Sendable {
    let metric: GoalMetric
    let period: GoalPeriod
    let activityCategoryID: String?
    let targetValue: Int

    init(_ draft: ActivityGoalDraft) {
        metric = draft.metric
        period = draft.period
        activityCategoryID = draft.categoryID?.uuidString.lowercased()
        targetValue = draft.targetValue
    }
}

struct UpdateActivityGoalRequest: Encodable, Sendable {
    let targetValue: Int
}

struct GoalCategoryResponse: Decodable, Sendable {
    let id: UUID
    let code: String
    let nameFr: String
    let nameEn: String

    var category: ActivityGoalCategory {
        ActivityGoalCategory(id: id, code: code, name: LocalizedName(fr: nameFr, en: nameEn))
    }
}

// Tableau de bord du jour : seule la progression des objectifs d'activité est lue ici.
struct DashboardGoalsResponse: Decodable, Sendable {
    struct Progress: Decodable, Sendable {
        let activityGoalID: UUID
        let achievedValue: Decimal
        let percent: Decimal
        let reached: Bool
    }

    let activityGoals: [Progress]

    var progress: [ActivityGoalProgress] {
        activityGoals.map {
            ActivityGoalProgress(goalID: $0.activityGoalID, achieved: $0.achievedValue, percent: $0.percent, reached: $0.reached)
        }
    }
}

// MARK: - Pesées

struct WeighInResponse: Decodable, Sendable {
    let id: UUID
    let weighedOn: LocalDate
    let weightKg: Decimal
    let source: WeighIn.Source
    let healthUUID: UUID?

    var weighIn: WeighIn {
        WeighIn(id: id, weighedOn: weighedOn, weightKg: weightKg, source: source, healthUUID: healthUUID)
    }
}

struct CreateWeighInRequest: Encodable, Sendable {
    let weighedOn: LocalDate
    let weightKg: Decimal
    let healthUUID: String?
    let replaceExisting: Bool

    private enum CodingKeys: String, CodingKey {
        case weighedOn, weightKg, healthUUID, replaceExisting
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(weighedOn, forKey: .weighedOn)
        try container.encode(weightKg, forKey: .weightKg)
        try container.encodeIfPresent(healthUUID, forKey: .healthUUID)
        try container.encode(replaceExisting, forKey: .replaceExisting)
    }
}

// MARK: - Rappels

struct ReminderSettingResponse: Decodable, Sendable {
    let kind: String
    let isEnabled: Bool
    let sendTime: String

    // Un type inconnu de cette version de l'app est ignoré.
    var setting: ReminderSetting? {
        guard let kind = ReminderKind(rawValue: kind) else { return nil }
        return ReminderSetting(kind: kind, isEnabled: isEnabled, time: ReminderTime(sendTime) ?? .defaultTime)
    }
}

struct UpdateReminderSettingRequest: Encodable, Sendable {
    let isEnabled: Bool
    let sendTime: String
}

// MARK: - Compte

struct UpdateProfileRequest: Encodable, Sendable {
    let firstName: String?
    let lastName: String?
    let email: String?

    private enum CodingKeys: String, CodingKey {
        case firstName, lastName, email
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(firstName, forKey: .firstName)
        try container.encodeIfPresent(lastName, forKey: .lastName)
        try container.encodeIfPresent(email, forKey: .email)
    }
}

struct UpdatePasswordRequest: Encodable, Sendable {
    let currentPassword: String
    let newPassword: String
    let newPasswordConfirmation: String
}

struct UpdateTimeZoneRequest: Encodable, Sendable {
    let timeZone: String
}

struct PasswordConfirmationRequest: Encodable, Sendable {
    let password: String
}

// Réponse de PATCH /appios/health-consents/withdraw (RG11). Le décompte effacé n'est pas affiché.
struct WithdrawHealthConsentResponse: Decodable, Sendable {
    let consent: HealthConsentResponse
    let calorieGoalMode: CalorieGoalMode?
    let manualKcal: Int?

    var withdrawal: ConsentWithdrawal {
        ConsentWithdrawal(calorieGoalMode: calorieGoalMode, manualKcal: manualKcal)
    }
}
