import Fluent
import Foundation
import SQLKit

/// Contenu de l'export : les repas, les séances ou les deux
enum ExportContent: String, Sendable {
    case meals, activities, all
}

/// Export CSV d'une période (UC27, US25, RG09, RG31, RG33, RG38). Une ligne par ligne de repas et par séance,
/// du compte du jeton seulement.
enum ExportService {
    /// En-tête exact de l'OpenAPI
    static let columns = ["record_type", "date", "meal_type", "food_name", "quantity_g", "portion_label", "portion_count",
                          "kcal", "protein_g", "carbs_g", "fat_g", "activity_type", "activity_category", "performed_at",
                          "duration_min", "kcal_status", "source"]

    /// `zakfit-AAAA-MM-JJ-AAAA-MM-JJ.csv`
    static func fileName(from: LocalDate, to: LocalDate) -> String {
        "zakfit-\(from)-\(to).csv"
    }

    /// Décision 7 de Slimane (04/12) :
    /// - une cellule qui commence par `=`, `+`, `-`, `@`, une tabulation ou un retour chariot est précédée d'une
    ///   apostrophe, pour qu'un tableur ne la lise pas comme une formule (un aliment personnel peut s'appeler
    ///   « =HYPERLINK(…) », et certains tableurs sautent une tabulation ou un retour chariot de tête) ;
    /// - puis guillemets selon la RFC 4180 : une cellule qui contient une virgule, un guillemet ou un saut de ligne
    ///   est entourée de guillemets, et ses guillemets sont doublés (« Porc, côte grillée »).
    static func cell(_ value: String) -> String {
        var text = value
        if let first = text.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) { text = "'" + text }
        if text.unicodeScalars.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            text = "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return text
    }

    /// Le fichier, lignes terminées par CRLF (RFC 4180), trié par jour, les repas avant les séances
    static func csv(user: User, from: LocalDate, to: LocalDate, content: ExportContent, lang: FoodSearch.Lang,
                    on db: any Database) async throws -> String {
        let records = try await rows(userID: try user.requireID(), from: from, to: to, content: content, lang: lang, on: db)
        return ([columns] + records).map { $0.map(cell).joined(separator: ",") + "\r\n" }.joined()
    }

    /// `UNION ALL` des lignes de repas (jointes à l'aliment et à l'unité) et des séances non ignorées (jointes au type et
    /// à la catégorie) de la plage (05-contrat-api.md §4). Les décimales sont relues en texte, à la précision de la
    /// colonne (100.00). Noms dans la langue demandée (RG49), le français à défaut d'un nom anglais.
    private static func rows(userID: UUID, from: LocalDate, to: LocalDate, content: ExportContent, lang: FoodSearch.Lang,
                             on db: any Database) async throws -> [[String]] {
        let sql = db as! any SQLDatabase
        let (foodName, portionLabel, typeName, categoryName): (SQLQueryString, SQLQueryString, SQLQueryString, SQLQueryString) =
            switch lang {
            case .fr: ("f.name_fr", "fp.label_fr", "t.name_fr", "c.name_fr")
            case .en: ("COALESCE(f.name_en, f.name_fr)", "COALESCE(fp.label_en, fp.label_fr)", "t.name_en", "c.name_en")
            }
        // Une ligne de repas : meal_type, aliment, quantités et valeurs ; les colonnes des séances restent vides
        let mealItems: SQLQueryString = """
            SELECT 0 AS kind, m.eaten_on AS day, m.meal_type AS meal_type, \(foodName) AS food_name,
                   CAST(mi.quantity_g AS CHAR) AS quantity_g, \(portionLabel) AS portion_label,
                   CAST(mi.portion_count AS CHAR) AS portion_count, CAST(mi.kcal AS CHAR) AS kcal,
                   CAST(mi.protein_g AS CHAR) AS protein_g, CAST(mi.carbs_g AS CHAR) AS carbs_g, CAST(mi.fat_g AS CHAR) AS fat_g,
                   NULL AS activity_type, NULL AS activity_category, NULL AS performed_at, NULL AS duration_min,
                   NULL AS kcal_status, NULL AS source,
                   FIELD(m.meal_type, 'breakfast', 'lunch', 'dinner', 'snack') AS rank_type, m.created_at AS rank_time,
                   m.id_meal AS rank_id, f.name_fr AS rank_name, mi.id_meal_item AS rank_line
            FROM meal m
            JOIN meal_item mi ON mi.id_meal = m.id_meal
            JOIN food f ON f.id_food = mi.id_food
            LEFT JOIN food_portion fp ON fp.id_food_portion = mi.id_food_portion
            WHERE m.id_user = \(bind: userID) AND m.eaten_on BETWEEN \(bind: from) AND \(bind: to)
            """
        // Une séance : kcal vides si non renseignées (RG31) ; les séances ignorées ne sont pas exportées (RG33)
        let activities: SQLQueryString = """
            SELECT 1 AS kind, a.performed_on AS day, NULL AS meal_type, NULL AS food_name, NULL AS quantity_g,
                   NULL AS portion_label, NULL AS portion_count, CAST(a.kcal AS CHAR) AS kcal, NULL AS protein_g,
                   NULL AS carbs_g, NULL AS fat_g, \(typeName) AS activity_type, \(categoryName) AS activity_category,
                   a.performed_at AS performed_at, a.duration_min AS duration_min, a.kcal_status AS kcal_status,
                   a.source AS source, 0 AS rank_type, a.performed_at AS rank_time, a.id_activity AS rank_id,
                   NULL AS rank_name, a.id_activity AS rank_line
            FROM activity a
            JOIN activity_type t ON t.id_activity_type = a.id_activity_type
            JOIN activity_category c ON c.id_activity_category = t.id_activity_category
            WHERE a.id_user = \(bind: userID) AND a.is_ignored = FALSE AND a.performed_on BETWEEN \(bind: from) AND \(bind: to)
            """
        let union: SQLQueryString = switch content {
        case .meals: mealItems
        case .activities: activities
        case .all: "\(mealItems) UNION ALL \(activities)"
        }
        let formatter = ISO8601DateFormatter()
        return try await sql.raw("""
            SELECT * FROM (\(union)) x ORDER BY day, kind, rank_type, rank_time, rank_id, rank_name, rank_line
            """).all().map { row in
            func text(_ column: String) throws -> String { try row.decode(column: column, as: String?.self) ?? "" }
            let day = try row.decode(column: "day", as: LocalDate.self).description
            if try row.decode(column: "kind", as: Int.self) == 0 {
                return ["meal_item", day, try text("meal_type"), try text("food_name"), try text("quantity_g"),
                        try text("portion_label"), try text("portion_count"), try text("kcal"), try text("protein_g"),
                        try text("carbs_g"), try text("fat_g"), "", "", "", "", "", ""]
            }
            let performedAt = try row.decode(column: "performed_at", as: Date?.self).map(formatter.string(from:)) ?? ""
            let duration = try row.decode(column: "duration_min", as: Int?.self).map(String.init) ?? ""
            return ["activity", day, "", "", "", "", "", try text("kcal"), "", "", "",
                    try text("activity_type"), try text("activity_category"), performedAt, duration,
                    try text("kcal_status"), try text("source")]
        }
    }
}
