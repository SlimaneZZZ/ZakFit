// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateFoodAllergen: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("food_allergen")
            .field("id_food", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("id_allergen", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_food", "id_allergen")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food_allergen` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food_allergen` ADD CONSTRAINT fk_food_allergen_food FOREIGN KEY (id_food) REFERENCES `food` (id_food) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food_allergen` ADD CONSTRAINT fk_food_allergen_allergen FOREIGN KEY (id_allergen) REFERENCES `allergen` (id_allergen) ON DELETE RESTRICT"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("food_allergen").delete()
    }
}
