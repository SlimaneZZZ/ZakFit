// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateFood: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("food")
            .field("id_food", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("ciqual_code", .custom(#"VARCHAR(10) NULL"#))
            .field("name_fr", .custom(#"VARCHAR(150) NOT NULL"#))
            .field("name_en", .custom(#"VARCHAR(150) NULL"#))
            .field("kcal_100g", .custom(#"DECIMAL(7,3) NOT NULL"#))
            .field("protein_100g", .custom(#"DECIMAL(8,4) NOT NULL"#))
            .field("carbs_100g", .custom(#"DECIMAL(8,4) NOT NULL"#))
            .field("fat_100g", .custom(#"DECIMAL(8,4) NOT NULL"#))
            .field("fiber_100g", .custom(#"DECIMAL(8,4) NULL"#))
            .field("alcohol_100g", .custom(#"DECIMAL(8,4) NULL"#))
            .field("contains_meat", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("contains_pork", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("contains_animal_product", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("contains_alcohol", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("labels_verified", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("is_archived", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("created_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_food_group", .custom(#"VARBINARY(16) NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NULL"#))
            .compositeIdentifier(over: "id_food")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT fk_food_food_group FOREIGN KEY (id_food_group) REFERENCES `food_group` (id_food_group) ON DELETE RESTRICT"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT fk_food_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT uq_food_ciqual UNIQUE (ciqual_code)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT ck_food_kcal CHECK (kcal_100g BETWEEN 0 AND 900)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT ck_food_macros CHECK (protein_100g BETWEEN 0 AND 100 AND carbs_100g BETWEEN 0 AND 100 AND fat_100g BETWEEN 0 AND 100 AND protein_100g + carbs_100g + fat_100g <= IF(id_user IS NULL, 100.5, 100))"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT ck_food_labels CHECK ((contains_pork = FALSE OR contains_meat = TRUE) AND (contains_meat = FALSE OR contains_animal_product = TRUE) AND (alcohol_100g IS NULL OR alcohol_100g < 0.5 OR contains_alcohol = TRUE))"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT ck_food_group CHECK (id_user IS NOT NULL OR id_food_group IS NOT NULL)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT ck_food_others CHECK ((fiber_100g IS NULL OR fiber_100g BETWEEN 0 AND 100) AND (alcohol_100g IS NULL OR alcohol_100g BETWEEN 0 AND 100))"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT ck_food_custom_no_ciqual CHECK (id_user IS NULL OR ciqual_code IS NULL)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `food` ADD CONSTRAINT ck_food_base_name_en CHECK (id_user IS NOT NULL OR name_en IS NOT NULL)"#)).run()
        try await sql.raw(SQLQueryString(#"CREATE INDEX ix_food_name_fr ON `food` (name_fr)"#)).run()
        try await sql.raw(SQLQueryString(#"CREATE INDEX ix_food_name_en ON `food` (name_en)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("food").delete()
    }
}
