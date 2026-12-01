// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateAllergen: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("allergen")
            .field("id_allergen", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("code", .custom(#"VARCHAR(30) NOT NULL"#))
            .field("name_fr", .custom(#"VARCHAR(120) NOT NULL"#))
            .field("name_en", .custom(#"VARCHAR(120) NOT NULL"#))
            .compositeIdentifier(over: "id_allergen")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `allergen` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `allergen` ADD CONSTRAINT uq_allergen_code UNIQUE (code)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("allergen").delete()
    }
}
