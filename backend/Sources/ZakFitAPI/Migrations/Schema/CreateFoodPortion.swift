// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateFoodPortion: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("food_portion")
            .field("id_food_portion", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("label_fr", .custom(#"VARCHAR(120) NOT NULL"#))
            .field("label_en", .custom(#"VARCHAR(120) NULL"#))
            .field("grams", .custom(#"DECIMAL(7,2) NOT NULL"#))
            .field("provenance", .custom(#"VARCHAR(200) NULL"#))
            .field("id_food", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_food_portion")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food_portion` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food_portion` ADD CONSTRAINT fk_food_portion_food FOREIGN KEY (id_food) REFERENCES `food` (id_food) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food_portion` ADD CONSTRAINT ck_food_portion_grams CHECK (grams > 0 AND grams <= 2000)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food_portion` ADD CONSTRAINT uq_food_portion_food UNIQUE (id_food_portion, id_food)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("food_portion").delete()
    }
}
