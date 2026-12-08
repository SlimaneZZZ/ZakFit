import Fluent
import Foundation
import SQLKit

/// Paramètres de la recherche d'aliments (UC12)
struct FoodSearch: Sendable {
    enum Lang: String, Sendable { case fr, en }

    let text: String?
    let includeIncompatible: Bool
    let foodGroupID: UUID?
    let onlyCustom: Bool
    let lang: Lang
    let page: Int
    let per: Int
}

/// Aliments de base et aliments personnalisés (RG18 à RG22). Un aliment personnalisé n'est visible
/// que par son créateur : celui d'un autre répond 404, comme s'il n'existait pas (RG09, RG19).
enum FoodService {
    // MARK: - Recherche et lecture

    /// RG19, RG21, RG22 : aliments de base et aliments personnels de l'utilisateur, hors archivés,
    /// incompatibles exclus sauf `includeIncompatible`. Les noms qui commencent par le texte d'abord.
    static func search(_ search: FoodSearch, user: User, on db: any Database) async throws -> PageDTO<FoodSummaryDTO> {
        let sql = db as! any SQLDatabase
        let userID = try user.requireID()
        let profile = try await CompatibilityService.dietProfile(userID: userID, on: db)

        var conditions: SQLQueryString = """
            f.is_archived = FALSE AND (f.id_user IS NULL OR f.id_user = \(bind: userID))
            """
        if search.onlyCustom { conditions += " AND f.id_user = \(bind: userID)" }
        if let groupID = search.foodGroupID { conditions += " AND f.id_food_group = \(bind: groupID)" }
        // Collation utf8mb4_unicode_ci : ni la casse ni les accents ne comptent. Les jokers du texte sont échappés.
        var startsWith = ""
        if let text = search.text {
            let escaped = likeEscaped(text)
            startsWith = escaped + "%"
            conditions += " AND (f.name_fr LIKE \(bind: "%" + escaped + "%") ESCAPE '!' OR f.name_en LIKE \(bind: "%" + escaped + "%") ESCAPE '!')"
        }
        if let profile, !search.includeIncompatible {
            conditions += CompatibilityService.compatibleOnly(profile)
        }

        let total = try await sql.raw("SELECT COUNT(*) AS n FROM food f WHERE \(conditions)")
            .first()?.decode(column: "n", as: Int.self) ?? 0

        // Colonne du tri tirée d'une liste fermée, jamais du texte de la requête
        let name: SQLQueryString = switch search.lang {
        case .fr: "f.name_fr"
        case .en: "COALESCE(f.name_en, f.name_fr)"
        }
        var order: SQLQueryString = ""
        if search.text != nil { order += "CASE WHEN \(name) LIKE \(bind: startsWith) ESCAPE '!' THEN 0 ELSE 1 END, " }
        order += "\(name), f.id_food"

        let rows = try await sql.raw("""
            SELECT f.id_food, f.ciqual_code, f.name_fr, f.name_en, f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g,
                   f.id_food_group, f.id_user, f.is_archived, f.contains_meat, f.contains_pork,
                   f.contains_animal_product, f.contains_alcohol, f.labels_verified
            FROM food f WHERE \(conditions)
            ORDER BY \(order)
            LIMIT \(bind: search.per) OFFSET \(bind: (search.page - 1) * search.per)
            """).all()
        let ids = try rows.map { try $0.decode(column: "id_food", as: UUID.self) }
        let allergens = try await allergenCodes(of: ids, on: sql)

        let items = try rows.map { row in
            let id = try row.decode(column: "id_food", as: UUID.self)
            let labels = FoodLabels(
                containsMeat: try row.decode(column: "contains_meat", as: Bool.self),
                containsPork: try row.decode(column: "contains_pork", as: Bool.self),
                containsAnimalProduct: try row.decode(column: "contains_animal_product", as: Bool.self),
                containsAlcohol: try row.decode(column: "contains_alcohol", as: Bool.self),
                labelsVerified: try row.decode(column: "labels_verified", as: Bool.self),
                allergens: allergens[id] ?? [])
            return FoodSummaryDTO(
                id: id,
                ciqualCode: try row.decode(column: "ciqual_code", as: String?.self),
                nameFr: try row.decode(column: "name_fr", as: String.self),
                nameEn: try row.decode(column: "name_en", as: String?.self),
                kcal100g: try row.decode(column: "kcal_100g", as: Decimal.self),
                protein100g: try row.decode(column: "protein_100g", as: Decimal.self),
                carbs100g: try row.decode(column: "carbs_100g", as: Decimal.self),
                fat100g: try row.decode(column: "fat_100g", as: Decimal.self),
                foodGroupID: try row.decode(column: "id_food_group", as: UUID?.self),
                isCustom: try row.decode(column: "id_user", as: UUID?.self) != nil,
                isArchived: try row.decode(column: "is_archived", as: Bool.self),
                compatibility: CompatibilityService.compatibility(labels, profile: profile))
        }
        return PageDTO(items: items, metadata: .init(page: search.page, per: search.per, total: total))
    }

    /// UC12, UC14. Un aliment archivé reste lisible (RG22).
    static func show(foodID: UUID, user: User, on db: any Database) async throws -> FoodDetailResponseDTO {
        let food = try await visibleFood(foodID, userID: try user.requireID(), on: db)
        return try await detail(food, user: user, on: db)
    }

    // MARK: - Aliment personnalisé

    /// UC13, RG18 à RG21. Les unités facultatives sont créées avec l'aliment.
    static func create(_ dto: CreateCustomFoodDTO, user: User, now: Date, on database: any Database) async throws -> FoodDetailResponseDTO {
        let userID = try user.requireID()
        let draft = FoodDraft(
            nameFr: dto.nameFr, nameEn: dto.nameEn, kcal: dto.kcal100g, protein: dto.protein100g,
            carbs: dto.carbs100g, fat: dto.fat100g, fiber: dto.fiber100g, alcohol: dto.alcohol100g,
            foodGroupID: dto.foodGroupID, containsMeat: dto.containsMeat ?? false, containsPork: dto.containsPork ?? false,
            containsAnimalProduct: dto.containsAnimalProduct ?? false, containsAlcohol: dto.containsAlcohol ?? false,
            labelsVerified: dto.labelsVerified ?? false)
        let portions = try (dto.portions ?? []).map { try checkedPortion($0) }
        guard portions.count <= 10 else { throw FoodsError.tooManyPortions }
        return try await database.transaction { db in
            let food = Food(userID: userID, now: now)
            try await apply(draft, to: food, on: db)
            try await food.create(on: db)
            let foodID = try food.requireID()
            try await replaceAllergens(dto.allergenIDs ?? [], foodID: foodID, on: db)
            for portion in portions {
                try await FoodPortion(labelFr: portion.labelFr, labelEn: portion.labelEn, grams: portion.grams,
                                      foodID: foodID).create(on: db)
            }
            return try await detail(food, user: user, on: db)
        }
    }

    /// UC13, RG25. Les contrôles portent sur l'état final ; les lignes de repas gardent leurs valeurs figées.
    static func update(foodID: UUID, _ dto: UpdateCustomFoodDTO, user: User, on database: any Database) async throws -> FoodDetailResponseDTO {
        guard !dto.isEmpty else { throw FoodsError.emptyUpdate }
        if case .null = dto.allergenIDs { throw FoodsError.nullField("allergenIDs") }
        let userID = try user.requireID()
        return try await database.transaction { db in
            let food = try await lockedCustomFood(foodID, userID: userID, on: db)
            guard !food.isArchived else { throw FoodsError.archived }
            let draft = FoodDraft(
                nameFr: try dto.nameFr.required(food.nameFr, field: "nameFr"),
                nameEn: dto.nameEn.applied(to: food.nameEn),
                kcal: try dto.kcal100g.required(food.kcal100g, field: "kcal100g"),
                protein: try dto.protein100g.required(food.protein100g, field: "protein100g"),
                carbs: try dto.carbs100g.required(food.carbs100g, field: "carbs100g"),
                fat: try dto.fat100g.required(food.fat100g, field: "fat100g"),
                fiber: dto.fiber100g.applied(to: food.fiber100g),
                alcohol: dto.alcohol100g.applied(to: food.alcohol100g),
                foodGroupID: dto.foodGroupID.applied(to: food.foodGroupID),
                containsMeat: try dto.containsMeat.required(food.containsMeat, field: "containsMeat"),
                containsPork: try dto.containsPork.required(food.containsPork, field: "containsPork"),
                containsAnimalProduct: try dto.containsAnimalProduct.required(food.containsAnimalProduct, field: "containsAnimalProduct"),
                containsAlcohol: try dto.containsAlcohol.required(food.containsAlcohol, field: "containsAlcohol"),
                labelsVerified: try dto.labelsVerified.required(food.labelsVerified, field: "labelsVerified"))
            try await apply(draft, to: food, on: db)
            try await food.save(on: db)
            if case .value(let ids) = dto.allergenIDs {
                try await replaceAllergens(ids, foodID: foodID, on: db)
            }
            return try await detail(food, user: user, on: db)
        }
    }

    /// RG22 : un aliment jamais utilisé dans un repas ni dans un favori est supprimé, avec ses unités ;
    /// un aliment déjà utilisé est archivé. Le verrou de l'aliment fait attendre un repas simultané (voir NutritionLines).
    static func delete(foodID: UUID, user: User, on database: any Database) async throws -> DeletionOutcomeDTO {
        let userID = try user.requireID()
        return try await database.transaction { db in
            let sql = db as! any SQLDatabase
            let food = try await lockedCustomFood(foodID, userID: userID, on: db)
            let uses = try await sql.raw("""
                SELECT (SELECT COUNT(*) FROM meal_item WHERE id_food = \(bind: foodID))
                     + (SELECT COUNT(*) FROM favorite_item WHERE id_food = \(bind: foodID)) AS n
                """).first()?.decode(column: "n", as: Int.self) ?? 0
            if uses > 0 {
                food.isArchived = true
                try await food.save(on: db)
                return DeletionOutcomeDTO(id: foodID, outcome: .archived)
            }
            // Les unités et les allergènes de l'aliment partent en cascade
            try await sql.raw("DELETE FROM food WHERE id_food = \(bind: foodID)").run()
            return DeletionOutcomeDTO(id: foodID, outcome: .deleted)
        }
    }

    // MARK: - Unités

    /// UC13, RG20, RG49. Aliment de base : 403. Aliment archivé : 409.
    static func addPortion(foodID: UUID, _ dto: CreateFoodPortionDTO, user: User, on database: any Database) async throws -> FoodPortionResponseDTO {
        let userID = try user.requireID()
        let checked = try checkedPortion(dto)
        return try await database.transaction { db in
            let food = try await lockedCustomFood(foodID, userID: userID, on: db)
            guard !food.isArchived else { throw FoodsError.archived }
            let portion = FoodPortion(labelFr: checked.labelFr, labelEn: checked.labelEn, grams: checked.grams, foodID: foodID)
            try await portion.create(on: db)
            return try FoodPortionResponseDTO(portion)
        }
    }

    /// UC13, RG20. Une unité utilisée par une ligne de repas ou de favori ne se supprime pas : 409.
    static func deletePortion(foodID: UUID, portionID: UUID, user: User, on database: any Database) async throws {
        let userID = try user.requireID()
        do {
            try await database.transaction { db in
                let sql = db as! any SQLDatabase
                _ = try await lockedCustomFood(foodID, userID: userID, on: db)
                guard try await sql.raw("""
                    SELECT id_food_portion FROM food_portion
                    WHERE id_food_portion = \(bind: portionID) AND id_food = \(bind: foodID) FOR UPDATE
                    """).first() != nil else { throw FoodsError.portionNotFound }
                let uses = try await sql.raw("""
                    SELECT (SELECT COUNT(*) FROM meal_item WHERE id_food_portion = \(bind: portionID))
                         + (SELECT COUNT(*) FROM favorite_item WHERE id_food_portion = \(bind: portionID)) AS n
                    """).first()?.decode(column: "n", as: Int.self) ?? 0
                guard uses == 0 else { throw FoodsError.portionInUse }
                try await sql.raw("DELETE FROM food_portion WHERE id_food_portion = \(bind: portionID)").run()
            }
        } catch where isForeignKeyRestriction(error) {
            // Une ligne écrite entre le contrôle et la suppression : la clé RESTRICT de la base tranche
            throw FoodsError.portionInUse
        }
    }

    // MARK: - Outils

    /// Aliment de base ou personnel de l'utilisateur ; sinon 404 (RG09, RG19)
    static func visibleFood(_ foodID: UUID, userID: UUID, on db: any Database) async throws -> Food {
        guard let food = try await Food.query(on: db)
            .filter(\.$id == foodID)
            .group(.or, { $0.filter(\.$userID == nil).filter(\.$userID == userID) })
            .first() else { throw FoodsError.notFound }
        return food
    }

    /// Aliment personnel de l'utilisateur, verrouillé jusqu'à la fin de la transaction.
    /// Celui d'un autre : 404 (RG09). Un aliment de base : 403, il ne se modifie que dans le back-office.
    private static func lockedCustomFood(_ foodID: UUID, userID: UUID, on db: any Database) async throws -> Food {
        let sql = db as! any SQLDatabase
        guard let row = try await sql.raw("""
            SELECT id_user FROM food WHERE id_food = \(bind: foodID) FOR UPDATE
            """).first() else { throw FoodsError.notFound }
        switch try row.decode(column: "id_user", as: UUID?.self) {
        case nil: throw FoodsError.baseFoodReadOnly
        case let owner? where owner != userID: throw FoodsError.notFound
        default: break
        }
        guard let food = try await Food.find(foodID, on: db) else { throw FoodsError.notFound }
        return food
    }

    /// Détail : groupe, allergènes, unités et compatibilité pour l'utilisateur. Sans utilisateur (back-office),
    /// aucun profil n'est lu ; le back-office n'expose pas la compatibilité (hypothèse C8).
    static func detail(_ food: Food, user: User?, on db: any Database) async throws -> FoodDetailResponseDTO {
        let sql = db as! any SQLDatabase
        let foodID = try food.requireID()
        var group: FoodGroupResponseDTO?
        if let groupID = food.foodGroupID, let row = try await sql.raw("""
            SELECT ciqual_group_code, name_fr, name_en FROM food_group WHERE id_food_group = \(bind: groupID)
            """).first() {
            group = FoodGroupResponseDTO(id: groupID,
                                         ciqualGroupCode: try row.decode(column: "ciqual_group_code", as: String.self),
                                         nameFr: try row.decode(column: "name_fr", as: String.self),
                                         nameEn: try row.decode(column: "name_en", as: String.self))
        }
        let allergens = try await sql.raw("""
            SELECT a.id_allergen, a.code, a.name_fr, a.name_en
            FROM food_allergen fa JOIN allergen a ON a.id_allergen = fa.id_allergen
            WHERE fa.id_food = \(bind: foodID) ORDER BY a.code
            """).all().map {
                AllergenResponseDTO(id: try $0.decode(column: "id_allergen", as: UUID.self),
                                    code: try $0.decode(column: "code", as: String.self),
                                    nameFr: try $0.decode(column: "name_fr", as: String.self),
                                    nameEn: try $0.decode(column: "name_en", as: String.self))
            }
        let portions = try await FoodPortion.query(on: db)
            .filter(\.$foodID == foodID)
            .sort(\.$grams)
            .sort(\.$labelFr)
            .all()
            .map(FoodPortionResponseDTO.init)
        var profile: DietProfile?
        if let user { profile = try await CompatibilityService.dietProfile(userID: try user.requireID(), on: db) }
        let labels = FoodLabels(containsMeat: food.containsMeat, containsPork: food.containsPork,
                                containsAnimalProduct: food.containsAnimalProduct, containsAlcohol: food.containsAlcohol,
                                labelsVerified: food.labelsVerified, allergens: allergens.map { ($0.id, $0.code) })
        return FoodDetailResponseDTO(
            id: foodID, ciqualCode: food.ciqualCode, nameFr: food.nameFr, nameEn: food.nameEn,
            kcal100g: food.kcal100g, protein100g: food.protein100g, carbs100g: food.carbs100g, fat100g: food.fat100g,
            fiber100g: food.fiber100g, alcohol100g: food.alcohol100g,
            containsMeat: food.containsMeat, containsPork: food.containsPork,
            containsAnimalProduct: food.containsAnimalProduct, containsAlcohol: food.containsAlcohol,
            labelsVerified: food.labelsVerified, isArchived: food.isArchived, isCustom: food.isCustom,
            foodGroup: group, allergens: allergens, portions: portions,
            compatibility: CompatibilityService.compatibility(labels, profile: profile), createdAt: food.createdAt)
    }

    /// Codes des allergènes de plusieurs aliments, en une requête
    private static func allergenCodes(of foodIDs: [UUID], on sql: any SQLDatabase) async throws -> [UUID: [(id: UUID, code: String)]] {
        guard !foodIDs.isEmpty else { return [:] }
        var result: [UUID: [(id: UUID, code: String)]] = [:]
        for row in try await sql.raw("""
            SELECT fa.id_food, a.id_allergen, a.code FROM food_allergen fa JOIN allergen a ON a.id_allergen = fa.id_allergen
            WHERE fa.id_food IN (\(binds: foodIDs))
            """).all() {
            let foodID = try row.decode(column: "id_food", as: UUID.self)
            result[foodID, default: []].append((try row.decode(column: "id_allergen", as: UUID.self),
                                                try row.decode(column: "code", as: String.self)))
        }
        return result
    }

    /// État final d'un aliment, avant contrôle
    struct FoodDraft {
        let nameFr: String
        let nameEn: String?
        let kcal: Decimal
        let protein: Decimal
        let carbs: Decimal
        let fat: Decimal
        let fiber: Decimal?
        let alcohol: Decimal?
        let foodGroupID: UUID?
        let containsMeat: Bool
        let containsPork: Bool
        let containsAnimalProduct: Bool
        let containsAlcohol: Bool
        let labelsVerified: Bool
    }

    /// Contrôles RG18, RG19 et RG21, puis écriture dans le modèle. Les bornes portent sur les valeurs reçues ; les autres
    /// contrôles, sur les valeurs ramenées à la précision des colonnes (3 décimales pour l'énergie, 4 pour les grammes),
    /// c'est-à-dire sur ce qui sera stocké. Aliment de base (`base`, back-office) : nom anglais et groupe obligatoires,
    /// somme des macros jusqu'à 100,5 g (hypothèse C10, ck_food_macros).
    static func apply(_ draft: FoodDraft, to food: Food, base: Bool = false, on db: any Database) async throws {
        let nameFr = draft.nameFr.trimmingCharacters(in: .whitespacesAndNewlines)
        // MariaDB compte les points de code
        guard (1...150).contains(nameFr.unicodeScalars.count) else { throw FoodsError.invalidNameFr }
        var nameEn = draft.nameEn?.trimmingCharacters(in: .whitespacesAndNewlines)
        if nameEn?.isEmpty == true { nameEn = nil }
        if let nameEn, nameEn.unicodeScalars.count > 150 { throw FoodsError.invalidNameEn }
        if base, nameEn == nil { throw FoodsError.baseNameEnRequired }
        if base, draft.foodGroupID == nil { throw FoodsError.baseFoodGroupRequired }

        let kcal = draft.kcal.rounded(scale: 3)
        let protein = draft.protein.rounded(scale: 4)
        let carbs = draft.carbs.rounded(scale: 4)
        let fat = draft.fat.rounded(scale: 4)
        let fiber = draft.fiber?.rounded(scale: 4)
        let alcohol = draft.alcohol?.rounded(scale: 4)
        let grams: ClosedRange<Decimal> = 0...100
        guard (0...900).contains(draft.kcal) else { throw FoodsError.kcalOutOfRange }
        for (value, label) in [(draft.protein, "les protéines"), (draft.carbs, "les glucides"), (draft.fat, "les lipides")] where !grams.contains(value) {
            throw FoodsError.macroOutOfRange(label)
        }
        if let fiber = draft.fiber, !grams.contains(fiber) { throw FoodsError.macroOutOfRange("les fibres") }
        if let alcohol = draft.alcohol, !grams.contains(alcohol) { throw FoodsError.macroOutOfRange("l'alcool") }
        if base {
            guard protein + carbs + fat <= Decimal(string: "100.5")! else { throw FoodsError.baseMacroSumTooHigh }
        } else {
            guard protein + carbs + fat <= 100 else { throw FoodsError.macroSumTooHigh }
        }
        let computed = NutritionRules.computedEnergy(protein: protein, carbs: carbs, fat: fat, fiber: fiber, alcohol: alcohol)
        guard NutritionRules.energyIsConsistent(declared: kcal, computed: computed) else {
            throw FoodsError.energyMismatch(declared: kcal, computed: computed)
        }

        // RG21 : étiquettes cohérentes
        if draft.containsPork && !draft.containsMeat { throw FoodsError.porkWithoutMeat }
        if draft.containsMeat && !draft.containsAnimalProduct { throw FoodsError.meatWithoutAnimalProduct }
        if let alcohol, alcohol >= Decimal(string: "0.5")!, !draft.containsAlcohol { throw FoodsError.alcoholWithoutLabel }

        if let groupID = draft.foodGroupID {
            let known = try await (db as! any SQLDatabase).raw("""
                SELECT COUNT(*) AS n FROM food_group WHERE id_food_group = \(bind: groupID)
                """).first()?.decode(column: "n", as: Int.self) ?? 0
            guard known == 1 else { throw FoodsError.unknownFoodGroup }
        }

        food.nameFr = nameFr
        food.nameEn = nameEn
        food.kcal100g = kcal
        food.protein100g = protein
        food.carbs100g = carbs
        food.fat100g = fat
        food.fiber100g = fiber
        food.alcohol100g = alcohol
        food.foodGroupID = draft.foodGroupID
        food.containsMeat = draft.containsMeat
        food.containsPork = draft.containsPork
        food.containsAnimalProduct = draft.containsAnimalProduct
        food.containsAlcohol = draft.containsAlcohol
        food.labelsVerified = draft.labelsVerified
    }

    /// RG17, RG21 : la liste envoyée remplace toute la liste
    static func replaceAllergens(_ ids: [UUID], foodID: UUID, on db: any Database) async throws {
        let sql = db as! any SQLDatabase
        guard Set(ids).count == ids.count else { throw FoodsError.duplicateAllergen }
        guard ids.count <= 14 else { throw FoodsError.tooManyAllergens }
        if !ids.isEmpty {
            let known = try await sql.raw("""
                SELECT COUNT(*) AS n FROM allergen WHERE id_allergen IN (\(binds: ids))
                """).first()?.decode(column: "n", as: Int.self) ?? 0
            guard known == ids.count else { throw FoodsError.unknownAllergen }
        }
        try await sql.raw("DELETE FROM food_allergen WHERE id_food = \(bind: foodID)").run()
        for id in ids {
            try await sql.raw("INSERT INTO food_allergen (id_food, id_allergen) VALUES (\(bind: foodID), \(bind: id))").run()
        }
    }

    /// RG20, RG49 : libellé de 1 à 120 caractères, `labelEn` vide reprend `labelFr`, poids de plus de 0 à 2 000 g.
    /// Unité d'un aliment de base (`base`, back-office, hypothèse C9) : `labelEn` obligatoire, `provenance` gardée
    /// (200 caractères au plus) ; ailleurs, `provenance` est ignorée.
    static func checkedPortion(_ dto: CreateFoodPortionDTO, base: Bool = false) throws
        -> (labelFr: String, labelEn: String, grams: Decimal, provenance: String?) {
        let labelFr = dto.labelFr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...120).contains(labelFr.unicodeScalars.count) else { throw FoodsError.invalidPortionLabelFr }
        var labelEn = dto.labelEn?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if labelEn.isEmpty {
            if base { throw FoodsError.basePortionLabelEnRequired }
            labelEn = labelFr
        }
        guard labelEn.unicodeScalars.count <= 120 else { throw FoodsError.invalidPortionLabelEn }
        let grams = dto.grams.rounded(scale: 2)
        guard dto.grams > 0, grams > 0, dto.grams <= 2000 else { throw FoodsError.invalidPortionGrams }
        var provenance: String?
        if base, let text = dto.provenance?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            guard text.unicodeScalars.count <= 200 else { throw FoodsError.invalidProvenance }
            provenance = text
        }
        return (labelFr, labelEn, grams, provenance)
    }

    /// Le texte recherché, avec `!`, `%` et `_` échappés pour LIKE … ESCAPE '!'
    static func likeEscaped(_ text: String) -> String {
        text.replacingOccurrences(of: "!", with: "!!")
            .replacingOccurrences(of: "%", with: "!%")
            .replacingOccurrences(of: "_", with: "!_")
    }

    /// Refus d'une clé étrangère RESTRICT (erreur 1451 de MariaDB)
    static func isForeignKeyRestriction(_ error: any Error) -> Bool {
        String(reflecting: error).contains("a foreign key constraint fails")
    }
}
