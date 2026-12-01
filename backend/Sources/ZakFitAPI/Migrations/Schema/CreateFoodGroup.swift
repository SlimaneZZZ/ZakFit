// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateFoodGroup: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("food_group")
            .field("id_food_group", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("ciqual_group_code", .custom(#"CHAR(2) NOT NULL"#))
            .field("name_fr", .custom(#"VARCHAR(120) NOT NULL"#))
            .field("name_en", .custom(#"VARCHAR(120) NOT NULL"#))
            .compositeIdentifier(over: "id_food_group")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food_group` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food_group` ADD CONSTRAINT uq_food_group_code UNIQUE (ciqual_group_code)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("food_group").delete()
    }
}
