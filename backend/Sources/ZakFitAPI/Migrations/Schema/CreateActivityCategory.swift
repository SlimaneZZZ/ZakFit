// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateActivityCategory: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("activity_category")
            .field("id_activity_category", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("code", .custom(#"VARCHAR(30) NOT NULL"#))
            .field("name_fr", .custom(#"VARCHAR(60) NOT NULL"#))
            .field("name_en", .custom(#"VARCHAR(60) NOT NULL"#))
            .compositeIdentifier(over: "id_activity_category")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_category` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_category` ADD CONSTRAINT uq_activity_category_code UNIQUE (code)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("activity_category").delete()
    }
}
