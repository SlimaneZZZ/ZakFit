import Fluent
import Foundation
import SQLKit

/// Référentiel des activités (RG29) : catégories, types du Compendium et groupes musculaires
enum ActivityCatalogService {
    /// Groupes musculaires, triés par nom français
    static func muscleGroups(on db: any Database) async throws -> [MuscleGroupResponseDTO] {
        try await (db as! any SQLDatabase).raw("""
            SELECT id_muscle_group, code, name_fr, name_en FROM muscle_group ORDER BY name_fr, code
            """).all().map(muscleGroup)
    }

    /// Catégories triées par nom français, chacune avec ses types non archivés triés par nom français
    static func categoriesWithTypes(on db: any Database) async throws -> [ActivityCategoryWithTypesDTO] {
        let categories = try await (db as! any SQLDatabase).raw("""
            SELECT id_activity_category, code, name_fr, name_en FROM activity_category ORDER BY name_fr, code
            """).all().map(category)
        let types = try await activeTypes(categoryID: nil, order: "c.name_fr, t.name_fr, t.id_activity_type", on: db)
        let byCategory = Dictionary(grouping: types.map(\.summary), by: \.activityCategoryID)
        return categories.map {
            ActivityCategoryWithTypesDTO(id: $0.id, code: $0.code, nameFr: $0.nameFr, nameEn: $0.nameEn,
                                         activityTypes: byCategory[$0.id] ?? [])
        }
    }

    /// Types non archivés, filtrés par catégorie si elle est donnée, triés par catégorie puis par nom dans la langue
    static func types(categoryID: UUID?, lang: FoodSearch.Lang, on db: any Database) async throws -> [ActivityTypeResponseDTO] {
        // Colonnes du tri tirées d'une liste fermée
        let order: SQLQueryString = switch lang {
        case .fr: "c.name_fr, c.code, t.name_fr, t.id_activity_type"
        case .en: "c.name_en, c.code, t.name_en, t.id_activity_type"
        }
        return try await activeTypes(categoryID: categoryID, order: order, on: db).map {
            ActivityTypeResponseDTO($0.summary, category: $0.category)
        }
    }

    // MARK: - Outils

    private static func activeTypes(categoryID: UUID?, order: SQLQueryString,
                                    on db: any Database) async throws -> [(summary: ActivityTypeSummaryDTO, category: ActivityCategoryResponseDTO)] {
        let sql = db as! any SQLDatabase
        var condition: SQLQueryString = "t.is_archived = FALSE"
        if let categoryID { condition += " AND t.id_activity_category = \(bind: categoryID)" }
        let rows = try await sql.raw("""
            SELECT t.id_activity_type, t.compendium_code, t.name_fr, t.name_en, t.met, t.difficulty,
                   t.instructions_fr, t.instructions_en, t.is_archived,
                   c.id_activity_category, c.code AS category_code, c.name_fr AS category_name_fr, c.name_en AS category_name_en
            FROM activity_type t
            JOIN activity_category c ON c.id_activity_category = t.id_activity_category
            WHERE \(condition)
            ORDER BY \(order)
            """).all()
        let muscles = try await muscleGroupsByType(on: sql)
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
            return (summary, category)
        }
    }

    /// Groupes musculaires de chaque type, triés par nom français
    private static func muscleGroupsByType(on sql: any SQLDatabase) async throws -> [UUID: [MuscleGroupResponseDTO]] {
        let rows = try await sql.raw("""
            SELECT tm.id_activity_type, m.id_muscle_group, m.code, m.name_fr, m.name_en
            FROM activity_type_muscle_group tm
            JOIN muscle_group m ON m.id_muscle_group = tm.id_muscle_group
            ORDER BY m.name_fr, m.code
            """).all()
        var result: [UUID: [MuscleGroupResponseDTO]] = [:]
        for row in rows {
            result[try row.decode(column: "id_activity_type", as: UUID.self), default: []].append(try muscleGroup(row))
        }
        return result
    }

    private static func muscleGroup(_ row: any SQLRow) throws -> MuscleGroupResponseDTO {
        MuscleGroupResponseDTO(id: try row.decode(column: "id_muscle_group", as: UUID.self),
                               code: try row.decode(column: "code", as: String.self),
                               nameFr: try row.decode(column: "name_fr", as: String.self),
                               nameEn: try row.decode(column: "name_en", as: String.self))
    }

    private static func category(_ row: any SQLRow) throws -> ActivityCategoryResponseDTO {
        ActivityCategoryResponseDTO(id: try row.decode(column: "id_activity_category", as: UUID.self),
                                    code: try row.decode(column: "code", as: String.self),
                                    nameFr: try row.decode(column: "name_fr", as: String.self),
                                    nameEn: try row.decode(column: "name_en", as: String.self))
    }
}
