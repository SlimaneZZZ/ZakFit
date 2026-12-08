import Foundation

// Page de Vapor : { "items": [...], "metadata": { "page", "per", "total" } }.
struct PageResponse<Item: Decodable & Sendable>: Decodable, Sendable {
    let items: [Item]
    let metadata: PageMetadataResponse

    func page<Model>(_ transform: (Item) -> Model) -> Page<Model> {
        Page(items: items.map(transform), page: metadata.page, per: metadata.per, total: metadata.total)
    }
}

struct PageMetadataResponse: Decodable, Sendable {
    let page: Int
    let per: Int
    let total: Int
}

// Les nombres de l'API (valeurs pour 100 g, grammes) arrivent en nombres JSON et se décodent en Decimal.
struct FoodSummaryResponse: Decodable, Sendable {
    let id: UUID
    // Ajouté à l'API le 07/12 : absent d'une réponse plus ancienne, d'où le décodage facultatif.
    let ciqualCode: String?
    let nameFr: String
    let nameEn: String?
    let kcal100g: Decimal
    let protein100g: Decimal
    let carbs100g: Decimal
    let fat100g: Decimal
    let foodGroupID: UUID?
    let isCustom: Bool
    let isArchived: Bool
    let compatibility: CompatibilityResponse

    var food: FoodSummary {
        FoodSummary(
            id: id,
            ciqualCode: ciqualCode,
            name: LocalizedName(fr: nameFr, en: nameEn),
            per100g: NutritionTotals(kcal: kcal100g, proteinG: protein100g, carbsG: carbs100g, fatG: fat100g),
            foodGroupID: foodGroupID,
            isCustom: isCustom,
            isArchived: isArchived,
            compatibility: compatibility.compatibility
        )
    }
}

struct FoodDetailResponse: Decodable, Sendable {
    let id: UUID
    let ciqualCode: String?
    let nameFr: String
    let nameEn: String?
    let kcal100g: Decimal
    let protein100g: Decimal
    let carbs100g: Decimal
    let fat100g: Decimal
    let fiber100g: Decimal?
    let alcohol100g: Decimal?
    let containsMeat: Bool
    let containsPork: Bool
    let containsAnimalProduct: Bool
    let containsAlcohol: Bool
    let labelsVerified: Bool
    let isArchived: Bool
    let isCustom: Bool
    let foodGroup: FoodGroupResponse?
    let allergens: [AllergenResponse]
    let portions: [FoodPortionResponse]
    let compatibility: CompatibilityResponse
    let createdAt: Date

    var food: FoodDetail {
        FoodDetail(
            id: id,
            ciqualCode: ciqualCode,
            name: LocalizedName(fr: nameFr, en: nameEn),
            per100g: NutritionTotals(kcal: kcal100g, proteinG: protein100g, carbsG: carbs100g, fatG: fat100g),
            fiber100g: fiber100g,
            alcohol100g: alcohol100g,
            containsMeat: containsMeat,
            containsPork: containsPork,
            containsAnimalProduct: containsAnimalProduct,
            containsAlcohol: containsAlcohol,
            labelsVerified: labelsVerified,
            isArchived: isArchived,
            isCustom: isCustom,
            foodGroup: foodGroup?.group,
            allergens: allergens.map(\.allergen),
            portions: portions.map(\.portion),
            compatibility: compatibility.compatibility,
            createdAt: createdAt
        )
    }
}

struct FoodGroupResponse: Decodable, Sendable {
    let id: UUID
    let ciqualGroupCode: String
    let nameFr: String
    let nameEn: String

    var group: FoodGroup {
        FoodGroup(id: id, ciqualGroupCode: ciqualGroupCode, name: LocalizedName(fr: nameFr, en: nameEn))
    }
}

// Réponse de GET /appios/allergens et allergènes d'une fiche.
struct AllergenResponse: Decodable, Sendable {
    let id: UUID
    let code: String
    let nameFr: String
    let nameEn: String

    var allergen: Allergen {
        Allergen(id: id, code: code, name: LocalizedName(fr: nameFr, en: nameEn))
    }
}

struct FoodPortionResponse: Decodable, Sendable {
    let id: UUID
    let labelFr: String
    let labelEn: String?
    let grams: Decimal
    let provenance: String?

    var portion: FoodPortion {
        FoodPortion(id: id, label: LocalizedName(fr: labelFr, en: labelEn), grams: grams, provenance: provenance)
    }
}

struct CompatibilityResponse: Decodable, Sendable {
    struct Conflict: Decodable, Sendable {
        let kind: ConflictKind
        let code: String
    }

    let status: CompatibilityStatus
    let conflicts: [Conflict]
    let notices: [CompatibilityNotice]

    var compatibility: Compatibility {
        Compatibility(
            status: status,
            conflicts: conflicts.map { CompatibilityConflict(kind: $0.kind, code: $0.code) },
            notices: notices
        )
    }
}
