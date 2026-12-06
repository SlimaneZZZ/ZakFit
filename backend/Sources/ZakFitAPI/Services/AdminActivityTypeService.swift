import Fluent
import Foundation
import SQLKit

/// Paramètres de la liste des types d'activité du back-office (UC35)
struct AdminActivityTypeSearch: Sendable {
    let text: String?
    let activityCategoryID: UUID?
    let archived: ArchivedFilter
    let lang: FoodSearch.Lang
    let page: Int
    let per: Int
}

/// Types d'activité du Compendium gérés par l'administrateur (UC35, RG29, RG46, RG48).
/// Le code et le MET ne se modifient jamais. Chaque écriture est journalisée dans sa transaction (RG48).
enum AdminActivityTypeService {
    // MARK: - Lecture

    /// Archivés compris si demandé ; triés par catégorie puis par nom dans la langue demandée
    static func list(_ search: AdminActivityTypeSearch, on db: any Database) async throws -> PageDTO<ActivityTypeResponseDTO> {
        let sql = db as! any SQLDatabase
        var conditions: SQLQueryString = "1 = 1"
        switch search.archived {
        case .active: conditions += " AND t.is_archived = FALSE"
        case .archived: conditions += " AND t.is_archived = TRUE"
        case .all: break
        }
        if let categoryID = search.activityCategoryID { conditions += " AND t.id_activity_category = \(bind: categoryID)" }
        if let text = search.text {
            let pattern = "%" + FoodService.likeEscaped(text) + "%"
            conditions += " AND (t.name_fr LIKE \(bind: pattern) ESCAPE '!' OR t.name_en LIKE \(bind: pattern) ESCAPE '!')"
        }
        let total = try await sql.raw("SELECT COUNT(*) AS n FROM activity_type t WHERE \(conditions)")
            .first()?.decode(column: "n", as: Int.self) ?? 0
        // Colonnes du tri tirées d'une liste fermée
        let order: SQLQueryString = switch search.lang {
        case .fr: "c.name_fr, c.code, t.name_fr, t.id_activity_type"
        case .en: "c.name_en, c.code, t.name_en, t.id_activity_type"
        }
        let items = try await types(conditions, order: order,
                                    limit: "LIMIT \(bind: search.per) OFFSET \(bind: (search.page - 1) * search.per)", on: sql)
        return PageDTO(items: items, metadata: .init(page: search.page, per: search.per, total: total))
    }

    static func show(typeID: UUID, on db: any Database) async throws -> ActivityTypeResponseDTO {
        guard let type = try await types("t.id_activity_type = \(bind: typeID)", order: "t.id_activity_type", limit: "",
                                         on: db as! any SQLDatabase).first else { throw ActivityTypesError.notFound }
        return type
    }

    // MARK: - Écritures

    /// UC35, RG29. Code unique (409), MET recopié tel quel, difficulté tirée du MET si absente. Journalisé `create`.
    static func create(_ dto: CreateActivityTypeDTO, admin: User, now: Date, on database: any Database) async throws -> ActivityTypeResponseDTO {
        let code = dto.compendiumCode
        guard code.count == 5, code.allSatisfy({ $0.isASCII && $0.isNumber }) else { throw ActivityTypesError.invalidCode }
        let nameFr = try checkedName(dto.nameFr, field: "nameFr")
        let nameEn = try checkedName(dto.nameEn, field: "nameEn")
        try checkMet(dto.met)
        let instructionsFr = try checkedInstructions(dto.instructionsFr, field: "instructionsFr")
        let instructionsEn = try checkedInstructions(dto.instructionsEn, field: "instructionsEn")
        let muscleGroupIDs = dto.muscleGroupIDs ?? []
        let typeID = UUID()
        do {
            try await database.transaction { db in
                let sql = db as! any SQLDatabase
                try await checkCategory(dto.activityCategoryID, on: sql)
                try await checkMuscleGroups(muscleGroupIDs, on: sql)
                guard try await sql.raw("""
                    SELECT id_activity_type FROM activity_type WHERE compendium_code = \(bind: code)
                    """).first() == nil else { throw ActivityTypesError.codeTaken }
                try await sql.raw("""
                    INSERT INTO activity_type (id_activity_type, compendium_code, name_fr, name_en, met, difficulty,
                                               instructions_fr, instructions_en, is_archived, id_activity_category)
                    VALUES (\(bind: typeID), \(bind: code), \(bind: nameFr), \(bind: nameEn), \(bind: dto.met),
                            \(bind: (dto.difficulty ?? difficulty(met: dto.met)).rawValue),
                            \(bind: instructionsFr), \(bind: instructionsEn), FALSE, \(bind: dto.activityCategoryID))
                    """).run()
                try await replaceMuscleGroups(muscleGroupIDs, typeID: typeID, on: sql)
                try await AdminActionService.log(.create, .activityType, targetID: typeID, admin: admin, now: now, on: db)
            }
        } catch where String(reflecting: error).contains("uq_activity_type_code") {
            // Deux créations simultanées du même code : l'index unique de la base tranche
            throw ActivityTypesError.codeTaken
        }
        return try await show(typeID: typeID, on: database)
    }

    /// UC35, RG29, RG46. Ni `met` ni `compendiumCode` (400). Journalisé `archive` quand `isArchived` passe à vrai,
    /// `update` sinon.
    static func update(typeID: UUID, _ dto: UpdateActivityTypeDTO, admin: User, now: Date,
                       on database: any Database) async throws -> ActivityTypeResponseDTO {
        if let field = dto.immutableFields.first { throw ActivityTypesError.immutableField(field) }
        guard !dto.isEmpty else { throw ActivityTypesError.emptyUpdate }
        try await database.transaction { db in
            let sql = db as! any SQLDatabase
            guard let row = try await sql.raw("""
                SELECT name_fr, name_en, difficulty, instructions_fr, instructions_en, is_archived, id_activity_category
                FROM activity_type WHERE id_activity_type = \(bind: typeID) FOR UPDATE
                """).first() else { throw ActivityTypesError.notFound }
            let nameFr = try checkedName(try required(dto.nameFr, field: "nameFr") ?? row.decode(column: "name_fr", as: String.self), field: "nameFr")
            let nameEn = try checkedName(try required(dto.nameEn, field: "nameEn") ?? row.decode(column: "name_en", as: String.self), field: "nameEn")
            let difficulty = try required(dto.difficulty, field: "difficulty") ?? row.decode(column: "difficulty", as: Difficulty.self)
            let instructionsFr = try checkedInstructions(
                dto.instructionsFr.applied(to: try row.decode(column: "instructions_fr", as: String?.self)), field: "instructionsFr")
            let instructionsEn = try checkedInstructions(
                dto.instructionsEn.applied(to: try row.decode(column: "instructions_en", as: String?.self)), field: "instructionsEn")
            let categoryID = try required(dto.activityCategoryID, field: "activityCategoryID")
                ?? row.decode(column: "id_activity_category", as: UUID.self)
            let wasArchived = try row.decode(column: "is_archived", as: Bool.self)
            let isArchived = try required(dto.isArchived, field: "isArchived") ?? wasArchived
            let muscleGroupIDs = try required(dto.muscleGroupIDs, field: "muscleGroupIDs")

            try await checkCategory(categoryID, on: sql)
            if let muscleGroupIDs { try await checkMuscleGroups(muscleGroupIDs, on: sql) }
            try await sql.raw("""
                UPDATE activity_type SET name_fr = \(bind: nameFr), name_en = \(bind: nameEn), difficulty = \(bind: difficulty.rawValue),
                       instructions_fr = \(bind: instructionsFr), instructions_en = \(bind: instructionsEn),
                       is_archived = \(bind: isArchived), id_activity_category = \(bind: categoryID)
                WHERE id_activity_type = \(bind: typeID)
                """).run()
            if let muscleGroupIDs { try await replaceMuscleGroups(muscleGroupIDs, typeID: typeID, on: sql) }
            try await AdminActionService.log(isArchived && !wasArchived ? .archive : .update, .activityType,
                                             targetID: typeID, admin: admin, now: now, on: db)
        }
        return try await show(typeID: typeID, on: database)
    }

    /// RG46 : jamais utilisé par une séance, supprimé avec ses liens aux groupes musculaires ; déjà utilisé, archivé.
    /// Journalisé `delete` ou `archive`.
    static func delete(typeID: UUID, admin: User, now: Date, on database: any Database) async throws -> DeletionOutcomeDTO {
        try await database.transaction { db in
            let sql = db as! any SQLDatabase
            guard try await sql.raw("""
                SELECT id_activity_type FROM activity_type WHERE id_activity_type = \(bind: typeID) FOR UPDATE
                """).first() != nil else { throw ActivityTypesError.notFound }
            // Lecture verrouillante : elle voit une séance validée pendant l'attente du verrou
            let uses = try await sql.raw("""
                SELECT COUNT(*) AS n FROM activity WHERE id_activity_type = \(bind: typeID) LOCK IN SHARE MODE
                """).first()?.decode(column: "n", as: Int.self) ?? 0
            if uses > 0 {
                try await sql.raw("UPDATE activity_type SET is_archived = TRUE WHERE id_activity_type = \(bind: typeID)").run()
                try await AdminActionService.log(.archive, .activityType, targetID: typeID, admin: admin, now: now, on: db)
                return DeletionOutcomeDTO(id: typeID, outcome: .archived)
            }
            // Les liens aux groupes musculaires partent en cascade
            try await sql.raw("DELETE FROM activity_type WHERE id_activity_type = \(bind: typeID)").run()
            try await AdminActionService.log(.delete, .activityType, targetID: typeID, admin: admin, now: now, on: db)
            return DeletionOutcomeDTO(id: typeID, outcome: .deleted)
        }
    }

    // MARK: - Outils

    /// RG29, 02-formules.md §7 : facile sous 3 MET, modérée de 3 à 5,9, difficile à partir de 6
    static func difficulty(met: Decimal) -> Difficulty {
        if met < 3 { return .easy }
        if met < 6 { return .moderate }
        return .hard
    }

    /// Valeur d'un champ obligatoire du PATCH : absent donne nil (valeur actuelle), null est refusé
    private static func required<T>(_ patch: Patch<T>, field: String) throws -> T? {
        switch patch {
        case .absent: nil
        case .null: throw ActivityTypesError.nullField(field)
        case .value(let value): value
        }
    }

    /// 1 à 80 caractères, comptés comme MariaDB (points de code)
    private static func checkedName(_ text: String, field: String) throws -> String {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(name.unicodeScalars.count) else { throw ActivityTypesError.invalidName(field) }
        return name
    }

    /// Facultatives, 2 000 caractères au plus ; un texte vide est enregistré comme absent
    private static func checkedInstructions(_ text: String?, field: String) throws -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        guard text.unicodeScalars.count <= 2000 else { throw ActivityTypesError.invalidInstructions(field) }
        return text
    }

    /// MET du Compendium : 1 ou plus, et une décimale au plus (DECIMAL(4,1)), contrôlé sur la valeur reçue pour qu'il
    /// soit enregistré sans arrondi
    private static func checkMet(_ met: Decimal) throws {
        guard met >= 1, met <= Decimal(string: "999.9")!, met.rounded(scale: 1) == met else { throw ActivityTypesError.invalidMet }
    }

    private static func checkCategory(_ categoryID: UUID, on sql: any SQLDatabase) async throws {
        guard try await sql.raw("""
            SELECT id_activity_category FROM activity_category WHERE id_activity_category = \(bind: categoryID)
            """).first() != nil else { throw ActivityTypesError.categoryNotFound }
    }

    private static func checkMuscleGroups(_ ids: [UUID], on sql: any SQLDatabase) async throws {
        guard Set(ids).count == ids.count else { throw ActivityTypesError.duplicateMuscleGroup }
        guard !ids.isEmpty else { return }
        let known = try await sql.raw("SELECT COUNT(*) AS n FROM muscle_group WHERE id_muscle_group IN (\(binds: ids))")
            .first()?.decode(column: "n", as: Int.self) ?? 0
        guard known == ids.count else { throw ActivityTypesError.muscleGroupNotFound }
    }

    /// La liste envoyée remplace toute la liste
    private static func replaceMuscleGroups(_ ids: [UUID], typeID: UUID, on sql: any SQLDatabase) async throws {
        try await sql.raw("DELETE FROM activity_type_muscle_group WHERE id_activity_type = \(bind: typeID)").run()
        for id in ids {
            try await sql.raw("""
                INSERT INTO activity_type_muscle_group (id_activity_type, id_muscle_group) VALUES (\(bind: typeID), \(bind: id))
                """).run()
        }
    }

    /// Types avec leur catégorie et leurs groupes musculaires (triés par nom français)
    private static func types(_ conditions: SQLQueryString, order: SQLQueryString, limit: SQLQueryString,
                              on sql: any SQLDatabase) async throws -> [ActivityTypeResponseDTO] {
        let rows = try await sql.raw("""
            SELECT t.id_activity_type, t.compendium_code, t.name_fr, t.name_en, t.met, t.difficulty,
                   t.instructions_fr, t.instructions_en, t.is_archived,
                   c.id_activity_category, c.code AS category_code, c.name_fr AS category_name_fr, c.name_en AS category_name_en
            FROM activity_type t
            JOIN activity_category c ON c.id_activity_category = t.id_activity_category
            WHERE \(conditions)
            ORDER BY \(order)
            \(limit)
            """).all()
        let ids = try rows.map { try $0.decode(column: "id_activity_type", as: UUID.self) }
        var muscles: [UUID: [MuscleGroupResponseDTO]] = [:]
        if !ids.isEmpty {
            for row in try await sql.raw("""
                SELECT tm.id_activity_type, m.id_muscle_group, m.code, m.name_fr, m.name_en
                FROM activity_type_muscle_group tm JOIN muscle_group m ON m.id_muscle_group = tm.id_muscle_group
                WHERE tm.id_activity_type IN (\(binds: ids))
                ORDER BY m.name_fr, m.code
                """).all() {
                muscles[try row.decode(column: "id_activity_type", as: UUID.self), default: []].append(MuscleGroupResponseDTO(
                    id: try row.decode(column: "id_muscle_group", as: UUID.self),
                    code: try row.decode(column: "code", as: String.self),
                    nameFr: try row.decode(column: "name_fr", as: String.self),
                    nameEn: try row.decode(column: "name_en", as: String.self)))
            }
        }
        return try rows.map { row in
            let id = try row.decode(column: "id_activity_type", as: UUID.self)
            let category = ActivityCategoryResponseDTO(
                id: try row.decode(column: "id_activity_category", as: UUID.self),
                code: try row.decode(column: "category_code", as: String.self),
                nameFr: try row.decode(column: "category_name_fr", as: String.self),
                nameEn: try row.decode(column: "category_name_en", as: String.self))
            let summary = ActivityTypeSummaryDTO(
                id: id,
                compendiumCode: try row.decode(column: "compendium_code", as: String.self),
                nameFr: try row.decode(column: "name_fr", as: String.self),
                nameEn: try row.decode(column: "name_en", as: String.self),
                met: try row.decode(column: "met", as: Decimal.self),
                difficulty: try row.decode(column: "difficulty", as: Difficulty.self),
                instructionsFr: try row.decode(column: "instructions_fr", as: String?.self),
                instructionsEn: try row.decode(column: "instructions_en", as: String?.self),
                isArchived: try row.decode(column: "is_archived", as: Bool.self),
                activityCategoryID: category.id,
                muscleGroups: muscles[id] ?? [])
            return ActivityTypeResponseDTO(summary, category: category)
        }
    }
}
