// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateMealItem: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("meal_item")
            .field("id_meal_item", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("quantity_g", .custom(#"DECIMAL(7,2) NOT NULL"#))
            .field("portion_count", .custom(#"DECIMAL(6,2) NULL"#))
            .field("kcal", .custom(#"DECIMAL(8,2) NOT NULL"#))
            .field("protein_g", .custom(#"DECIMAL(7,2) NOT NULL"#))
            .field("carbs_g", .custom(#"DECIMAL(7,2) NOT NULL"#))
            .field("fat_g", .custom(#"DECIMAL(7,2) NOT NULL"#))
            .field("estimated_g", .custom(#"DECIMAL(7,2) NULL"#))
            .field("id_meal", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("id_food", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("id_food_portion", .custom(#"VARBINARY(16) NULL"#))
            .compositeIdentifier(over: "id_meal_item")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal_item` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal_item` ADD CONSTRAINT fk_meal_item_meal FOREIGN KEY (id_meal) REFERENCES `meal` (id_meal) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal_item` ADD CONSTRAINT fk_meal_item_food FOREIGN KEY (id_food) REFERENCES `food` (id_food) ON DELETE RESTRICT"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal_item` ADD CONSTRAINT fk_meal_item_food_portion FOREIGN KEY (id_food_portion) REFERENCES `food_portion` (id_food_portion) ON DELETE RESTRICT"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal_item` ADD CONSTRAINT ck_meal_item_quantity CHECK (quantity_g BETWEEN 1 AND 5000)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal_item` ADD CONSTRAINT ck_meal_item_portion CHECK ((id_food_portion IS NULL) = (portion_count IS NULL) AND (portion_count IS NULL OR portion_count > 0))"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal_item` ADD CONSTRAINT ck_meal_item_values CHECK (kcal >= 0 AND protein_g >= 0 AND carbs_g >= 0 AND fat_g >= 0)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal_item` ADD CONSTRAINT fk_meal_item_portion_food FOREIGN KEY (id_food_portion, id_food) REFERENCES food_portion (id_food_portion, id_food) ON DELETE RESTRICT"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("meal_item").delete()
    }
}
