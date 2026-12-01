// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateActivityType: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("activity_type")
            .field("id_activity_type", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("compendium_code", .custom(#"CHAR(5) NOT NULL"#))
            .field("name_fr", .custom(#"VARCHAR(80) NOT NULL"#))
            .field("name_en", .custom(#"VARCHAR(80) NOT NULL"#))
            .field("met", .custom(#"DECIMAL(4,1) NOT NULL"#))
            .field("difficulty", .custom(#"ENUM('easy','moderate','hard') NOT NULL"#))
            .field("instructions_fr", .custom(#"VARCHAR(2000) NULL"#))
            .field("instructions_en", .custom(#"VARCHAR(2000) NULL"#))
            .field("is_archived", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("id_activity_category", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_activity_type")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_type` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_type` ADD CONSTRAINT fk_activity_type_activity_category FOREIGN KEY (id_activity_category) REFERENCES `activity_category` (id_activity_category) ON DELETE RESTRICT"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_type` ADD CONSTRAINT uq_activity_type_code UNIQUE (compendium_code)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_type` ADD CONSTRAINT ck_activity_type_met CHECK (met >= 1)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("activity_type").delete()
    }
}
