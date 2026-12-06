import Fluent
import Foundation
import SQLKit

/// Filtre d'archivage des listes du back-office
enum ArchivedFilter: String, Sendable {
    case active = "false"
    case archived = "true"
    case all
}

/// Paramètres de la liste des aliments de base (UC34)
struct BaseFoodSearch: Sendable {
    let text: String?
    let foodGroupID: UUID?
    let archived: ArchivedFilter
    let lang: FoodSearch.Lang
    let page: Int
    let per: Int
}

/// Aliments de base gérés par l'administrateur (UC34, RG18 à RG22, RG46, RG48, RG49). Les contrôles sont ceux de
/// FoodService, avec le paramètre « aliment de base ». Un aliment personnalisé reste privé : ici, il répond 404 (RG19).
/// Chaque écriture est journalisée dans sa transaction (RG48).
enum BaseFoodService {
    // MARK: - Lecture

    /// Aliments de base seulement, triés par nom dans la langue demandée
    static func list(_ search: BaseFoodSearch, on db: any Database) async throws -> PageDTO<AdminFoodSummaryDTO> {
        let sql = db as! any SQLDatabase
        var conditions: SQLQueryString = "f.id_user IS NULL"
        switch search.archived {
        case .active: conditions += " AND f.is_archived = FALSE"
        case .archived: conditions += " AND f.is_archived = TRUE"
        case .all: break
        }
        if let groupID = search.foodGroupID { conditions += " AND f.id_food_group = \(bind: groupID)" }
        if let text = search.text {
            let pattern = "%" + FoodService.likeEscaped(text) + "%"
            conditions += " AND (f.name_fr LIKE \(bind: pattern) ESCAPE '!' OR f.name_en LIKE \(bind: pattern) ESCAPE '!')"
        }
        let total = try await sql.raw("SELECT COUNT(*) AS n FROM food f WHERE \(conditions)")
            .first()?.decode(column: "n", as: Int.self) ?? 0
        // Colonne du tri tirée d'une liste fermée
        let name: SQLQueryString = search.lang == .en ? "f.name_en" : "f.name_fr"
        let rows = try await sql.raw("""
            SELECT f.id_food, f.ciqual_code, f.name_fr, f.name_en, f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g,
                   f.id_food_group, f.labels_verified, f.is_archived, f.created_at,
                   (SELECT COUNT(*) FROM meal_item mi WHERE mi.id_food = f.id_food)
                 + (SELECT COUNT(*) FROM favorite_item fi WHERE fi.id_food = f.id_food) AS usage_count
            FROM food f WHERE \(conditions)
            ORDER BY \(name), f.id_food
            LIMIT \(bind: search.per) OFFSET \(bind: (search.page - 1) * search.per)
            """).all()
        let items = try rows.map { row in
            AdminFoodSummaryDTO(
                id: try row.decode(column: "id_food", as: UUID.self),
                ciqualCode: try row.decode(column: "ciqual_code", as: String?.self),
                nameFr: try row.decode(column: "name_fr", as: String.self),
                // ck_food_base_name_en et ck_food_group : jamais vides pour un aliment de base
                nameEn: try row.decode(column: "name_en", as: String.self),
                kcal100g: try row.decode(column: "kcal_100g", as: Decimal.self),
                protein100g: try row.decode(column: "protein_100g", as: Decimal.self),
                carbs100g: try row.decode(column: "carbs_100g", as: Decimal.self),
                fat100g: try row.decode(column: "fat_100g", as: Decimal.self),
                foodGroupID: try row.decode(column: "id_food_group", as: UUID.self),
                labelsVerified: try row.decode(column: "labels_verified", as: Bool.self),
                isArchived: try row.decode(column: "is_archived", as: Bool.self),
                usageCount: try row.decode(column: "usage_count", as: Int.self),
                createdAt: try row.decode(column: "created_at", as: Date.self))
        }
        return PageDTO(items: items, metadata: .init(page: search.page, per: search.per, total: total))
    }

    /// Un aliment personnalisé répond 404 (RG19)
    static func show(foodID: UUID, on db: any Database) async throws -> BaseFoodDetailResponseDTO {
        guard let food = try await Food.query(on: db).filter(\.$id == foodID).filter(\.$userID == nil).first() else {
            throw FoodsError.notFound
        }
        return BaseFoodDetailResponseDTO(try await FoodService.detail(food, user: nil, on: db))
    }

    // MARK: - Écritures

    /// UC34, RG18 à RG21 (somme des macros jusqu'à 100,5 g), RG49. Journalisé `create`.
    static func create(_ dto: CreateBaseFoodDTO, admin: User, now: Date, on database: any Database) async throws -> BaseFoodDetailResponseDTO {
        let draft = FoodService.FoodDraft(
            nameFr: dto.nameFr, nameEn: dto.nameEn, kcal: dto.kcal100g, protein: dto.protein100g,
            carbs: dto.carbs100g, fat: dto.fat100g, fiber: dto.fiber100g, alcohol: dto.alcohol100g,
            foodGroupID: dto.foodGroupID, containsMeat: dto.containsMeat ?? false, containsPork: dto.containsPork ?? false,
            containsAnimalProduct: dto.containsAnimalProduct ?? false, containsAlcohol: dto.containsAlcohol ?? false,
            labelsVerified: dto.labelsVerified ?? false)
        let portions = try (dto.portions ?? []).map { try FoodService.checkedPortion($0, base: true) }
        guard portions.count <= 10 else { throw FoodsError.tooManyPortions }
        return try await database.transaction { db in
            let food = Food()
            food.id = UUID()
            food.ciqualCode = nil
            food.isArchived = false
            food.createdAt = now
            food.userID = nil
            try await FoodService.apply(draft, to: food, base: true, on: db)
            try await food.create(on: db)
            let foodID = try food.requireID()
            try await FoodService.replaceAllergens(dto.allergenIDs ?? [], foodID: foodID, on: db)
            for checked in portions {
                let portion = FoodPortion(labelFr: checked.labelFr, labelEn: checked.labelEn, grams: checked.grams, foodID: foodID)
                portion.provenance = checked.provenance
                try await portion.create(on: db)
            }
            try await AdminActionService.log(.create, .food, targetID: foodID, admin: admin, now: now, on: db)
            return BaseFoodDetailResponseDTO(try await FoodService.detail(food, user: nil, on: db))
        }
    }

    /// UC34, RG18, RG21, RG25, RG46. Contrôles sur l'état final ; un aliment archivé se modifie et se désarchive
    /// (hypothèse H19). Journalisé `archive` quand `isArchived` passe à vrai, `update` sinon.
    static func update(foodID: UUID, _ dto: UpdateBaseFoodDTO, admin: User, now: Date,
                       on database: any Database) async throws -> BaseFoodDetailResponseDTO {
        guard !dto.isEmpty else { throw FoodsError.emptyUpdate }
        let values = dto.values
        if case .null = values.allergenIDs { throw FoodsError.nullField("allergenIDs") }
        let archive: Bool? = switch dto.isArchived {
        case .absent: nil
        case .null: throw FoodsError.nullField("isArchived")
        case .value(let value): value
        }
        return try await database.transaction { db in
            let food = try await lockedBaseFood(foodID, on: db)
            let draft = FoodService.FoodDraft(
                nameFr: try values.nameFr.required(food.nameFr, field: "nameFr"),
                nameEn: values.nameEn.applied(to: food.nameEn),
                kcal: try values.kcal100g.required(food.kcal100g, field: "kcal100g"),
                protein: try values.protein100g.required(food.protein100g, field: "protein100g"),
                carbs: try values.carbs100g.required(food.carbs100g, field: "carbs100g"),
                fat: try values.fat100g.required(food.fat100g, field: "fat100g"),
                fiber: values.fiber100g.applied(to: food.fiber100g),
                alcohol: values.alcohol100g.applied(to: food.alcohol100g),
                foodGroupID: values.foodGroupID.applied(to: food.foodGroupID),
                containsMeat: try values.containsMeat.required(food.containsMeat, field: "containsMeat"),
                containsPork: try values.containsPork.required(food.containsPork, field: "containsPork"),
                containsAnimalProduct: try values.containsAnimalProduct.required(food.containsAnimalProduct, field: "containsAnimalProduct"),
                containsAlcohol: try values.containsAlcohol.required(food.containsAlcohol, field: "containsAlcohol"),
                labelsVerified: try values.labelsVerified.required(food.labelsVerified, field: "labelsVerified"))
            try await FoodService.apply(draft, to: food, base: true, on: db)
            let archiving = archive == true && !food.isArchived
            if let archive { food.isArchived = archive }
            try await food.save(on: db)
            if case .value(let ids) = values.allergenIDs {
                try await FoodService.replaceAllergens(ids, foodID: foodID, on: db)
            }
            try await AdminActionService.log(archiving ? .archive : .update, .food, targetID: foodID,
                                             admin: admin, now: now, on: db)
            return BaseFoodDetailResponseDTO(try await FoodService.detail(food, user: nil, on: db))
        }
    }

    /// RG46 : jamais utilisé dans un repas ni dans un favori, supprimé avec ses unités ; déjà utilisé, archivé.
    /// Journalisé `delete` ou `archive`. Le verrou de l'aliment fait attendre un repas simultané (voir NutritionLines).
    static func delete(foodID: UUID, admin: User, now: Date, on database: any Database) async throws -> DeletionOutcomeDTO {
        try await database.transaction { db in
            let sql = db as! any SQLDatabase
            let food = try await lockedBaseFood(foodID, on: db)
            let uses = try await sql.raw("""
                SELECT (SELECT COUNT(*) FROM meal_item WHERE id_food = \(bind: foodID))
                     + (SELECT COUNT(*) FROM favorite_item WHERE id_food = \(bind: foodID)) AS n
                """).first()?.decode(column: "n", as: Int.self) ?? 0
            if uses > 0 {
                // Déjà archivé : rien ne change, mais la demande est journalisée comme les autres
                food.isArchived = true
                try await food.save(on: db)
                try await AdminActionService.log(.archive, .food, targetID: foodID, admin: admin, now: now, on: db)
                return DeletionOutcomeDTO(id: foodID, outcome: .archived)
            }
            // Les unités et les allergènes de l'aliment partent en cascade
            try await sql.raw("DELETE FROM food WHERE id_food = \(bind: foodID)").run()
            try await AdminActionService.log(.delete, .food, targetID: foodID, admin: admin, now: now, on: db)
            return DeletionOutcomeDTO(id: foodID, outcome: .deleted)
        }
    }

    // MARK: - Unités

    /// UC34, RG20, RG49 (hypothèse C9 : `labelEn` obligatoire, `provenance` gardée). Aliment archivé : 409, comme
    /// dans l'app (hypothèse H19). Journalisé `update` sur l'aliment.
    static func addPortion(foodID: UUID, _ dto: CreateFoodPortionDTO, admin: User, now: Date,
                           on database: any Database) async throws -> FoodPortionResponseDTO {
        let checked = try FoodService.checkedPortion(dto, base: true)
        return try await database.transaction { db in
            let food = try await lockedBaseFood(foodID, on: db)
            guard !food.isArchived else { throw FoodsError.archived }
            let portion = FoodPortion(labelFr: checked.labelFr, labelEn: checked.labelEn, grams: checked.grams, foodID: foodID)
            portion.provenance = checked.provenance
            try await portion.create(on: db)
            try await AdminActionService.log(.update, .food, targetID: foodID, admin: admin, now: now, on: db)
            return try FoodPortionResponseDTO(portion)
        }
    }

    /// UC34, RG20. Une unité utilisée par une ligne de repas ou de favori ne se supprime pas : 409.
    /// Journalisé `update` sur l'aliment (hypothèse C15).
    static func deletePortion(foodID: UUID, portionID: UUID, admin: User, now: Date, on database: any Database) async throws {
        do {
            try await database.transaction { db in
                let sql = db as! any SQLDatabase
                _ = try await lockedBaseFood(foodID, on: db)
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
                try await AdminActionService.log(.update, .food, targetID: foodID, admin: admin, now: now, on: db)
            }
        } catch where FoodService.isForeignKeyRestriction(error) {
            // Une ligne écrite entre le contrôle et la suppression : la clé RESTRICT de la base tranche
            throw FoodsError.portionInUse
        }
    }

    // MARK: - Outils

    /// Aliment de base verrouillé jusqu'à la fin de la transaction. Inconnu ou personnalisé : 404 (RG19).
    private static func lockedBaseFood(_ foodID: UUID, on db: any Database) async throws -> Food {
        guard let row = try await (db as! any SQLDatabase).raw("""
            SELECT id_user FROM food WHERE id_food = \(bind: foodID) FOR UPDATE
            """).first(), try row.decode(column: "id_user", as: UUID?.self) == nil,
              let food = try await Food.find(foodID, on: db) else { throw FoodsError.notFound }
        return food
    }
}
