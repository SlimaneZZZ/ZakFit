import Foundation

// Type d'activité dans GET /appios/activity-categories (schéma ActivityTypeSummary).
struct ActivityTypeSummaryResponse: Decodable, Sendable {
    let id: UUID
    let compendiumCode: String
    let nameFr: String
    let nameEn: String
    let met: Decimal
    let difficulty: ActivityDifficulty
    let isArchived: Bool
    let activityCategoryID: UUID

    var type: ActivityType {
        ActivityType(
            id: id,
            compendiumCode: compendiumCode,
            name: LocalizedName(fr: nameFr, en: nameEn),
            met: met,
            difficulty: difficulty,
            categoryID: activityCategoryID
        )
    }
}

// Catégorie et ses types non archivés (schéma ActivityCategoryWithTypes).
struct ActivityCategoryResponse: Decodable, Sendable {
    let id: UUID
    let code: String
    let nameFr: String
    let nameEn: String
    let activityTypes: [ActivityTypeSummaryResponse]

    var category: ActivityCategory {
        ActivityCategory(
            id: id,
            code: code,
            name: LocalizedName(fr: nameFr, en: nameEn),
            types: activityTypes.filter { !$0.isArchived }.map(\.type)
        )
    }
}

// Une séance (schéma Activity).
struct ActivityResponse: Decodable, Sendable {
    let id: UUID
    let performedAt: Date
    let performedOn: LocalDate
    let durationMin: Int
    let kcal: Decimal?
    let kcalStatus: KcalStatus
    let source: ActivitySource
    let healthUUID: UUID?
    let activityTypeID: UUID
    let activityTypeNameFr: String
    let activityTypeNameEn: String
    let activityCategoryID: UUID
    let activityCategoryCode: String

    var activity: Activity {
        Activity(
            id: id,
            performedAt: performedAt,
            performedOn: performedOn,
            durationMin: durationMin,
            kcal: kcal,
            kcalStatus: kcalStatus,
            source: source,
            healthUUID: healthUUID,
            typeID: activityTypeID,
            typeName: LocalizedName(fr: activityTypeNameFr, en: activityTypeNameEn),
            categoryID: activityCategoryID,
            categoryCode: activityCategoryCode
        )
    }
}

// Page au format de Vapor : `{ "items": [...], "metadata": { "page", "per", "total" } }`.
struct ActivityPageResponse: Decodable, Sendable {
    struct Metadata: Decodable, Sendable {
        let page: Int
        let per: Int
        let total: Int
    }

    let items: [ActivityResponse]
    let metadata: Metadata

    var page: Page<Activity> {
        Page(items: items.map(\.activity), page: metadata.page, per: metadata.per, total: metadata.total)
    }
}

// Réponse de POST /appios/activities/estimate : les champs vides arrivent à null.
struct ActivityEstimateResponse: Decodable, Sendable {
    let kcal: Decimal?
    let met: Decimal
    let weightKg: Decimal?
    let durationMin: Int
    let unavailableReason: EstimateUnavailableReason?
    let outsideFormulaAgeRange: Bool

    var estimate: ActivityEstimate {
        ActivityEstimate(
            kcal: kcal,
            met: met,
            weightKg: weightKg,
            durationMin: durationMin,
            unavailableReason: unavailableReason,
            outsideFormulaAgeRange: outsideFormulaAgeRange
        )
    }
}

// Corps de POST /appios/activities/estimate.
struct EstimateActivityRequest: Encodable, Sendable {
    let activityTypeID: UUID
    let durationMin: Int
}

// Corps de POST /appios/activities. `kcal` absent : l'API estime (RG31). `performedOn` est calculé par l'API.
struct CreateActivityRequest: Encodable, Sendable {
    let activityTypeID: UUID
    let performedAt: Date
    let durationMin: Int
    let kcal: Decimal?

    init(_ draft: ActivityDraft) {
        activityTypeID = draft.typeID
        performedAt = draft.performedAt
        durationMin = draft.durationMin
        kcal = draft.kcal
    }

    // Les nil ne sont pas envoyés.
    enum CodingKeys: String, CodingKey {
        case activityTypeID, performedAt, durationMin, kcal
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(activityTypeID, forKey: .activityTypeID)
        try container.encode(performedAt, forKey: .performedAt)
        try container.encode(durationMin, forKey: .durationMin)
        try container.encodeIfPresent(kcal, forKey: .kcal)
    }
}

// Corps de PATCH /appios/activities/{id} : champ absent = inchangé ; `kcal: null` = nouvelle estimation (RG31).
struct UpdateActivityRequest: Encodable, Sendable {
    let changes: ActivityChanges

    enum CodingKeys: String, CodingKey {
        case activityTypeID, performedAt, durationMin, kcal
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(changes.typeID, forKey: .activityTypeID)
        try container.encodeIfPresent(changes.performedAt, forKey: .performedAt)
        try container.encodeIfPresent(changes.durationMin, forKey: .durationMin)
        switch changes.kcal {
        case .unchanged:
            break
        case .entered(let kcal):
            try container.encode(kcal, forKey: .kcal)
        case .reestimate:
            try container.encodeNil(forKey: .kcal)
        }
    }
}

// PATCH /appios/activities/{id} avec le seul `healthUUID` : séance écrite par ZakFit dans Santé (RG33).
struct LinkActivityHealthRequest: Encodable, Sendable {
    let healthUUID: UUID
}
