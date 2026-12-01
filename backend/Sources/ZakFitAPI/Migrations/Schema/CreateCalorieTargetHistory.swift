// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateCalorieTargetHistory: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("calorie_target_history")
            .field("id_calorie_target_history", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("effective_from", .custom(#"DATE NOT NULL"#))
            .field("kcal_target", .custom(#"SMALLINT NOT NULL"#))
            .field("protein_g_target", .custom(#"SMALLINT NOT NULL"#))
            .field("carbs_g_target", .custom(#"SMALLINT NOT NULL"#))
            .field("fat_g_target", .custom(#"SMALLINT NOT NULL"#))
            .field("mode", .custom(#"ENUM('computed','manual') NOT NULL"#))
            .field("id_calorie_goal", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_calorie_target_history")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_target_history` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_target_history` ADD CONSTRAINT fk_calorie_target_history_calorie_goal FOREIGN KEY (id_calorie_goal) REFERENCES `calorie_goal` (id_calorie_goal) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_target_history` ADD CONSTRAINT uq_calorie_target_history_day UNIQUE (id_calorie_goal, effective_from)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_target_history` ADD CONSTRAINT ck_calorie_target_history_kcal CHECK (kcal_target BETWEEN 1200 AND 6000)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_target_history` ADD CONSTRAINT ck_calorie_target_history_grams CHECK (protein_g_target BETWEEN 0 AND 1000 AND carbs_g_target BETWEEN 0 AND 1000 AND fat_g_target BETWEEN 0 AND 1000)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("calorie_target_history").delete()
    }
}
