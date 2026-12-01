// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateCalorieGoal: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("calorie_goal")
            .field("id_calorie_goal", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("mode", .custom(#"ENUM('computed','manual') NOT NULL"#))
            .field("manual_kcal", .custom(#"SMALLINT NULL"#))
            .field("protein_g_target", .custom(#"SMALLINT NOT NULL"#))
            .field("carbs_g_target", .custom(#"SMALLINT NOT NULL"#))
            .field("fat_g_target", .custom(#"SMALLINT NOT NULL"#))
            .field("macros_custom", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("updated_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_calorie_goal")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_goal` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_goal` ADD CONSTRAINT fk_calorie_goal_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_goal` ADD CONSTRAINT uq_calorie_goal_id_user UNIQUE (id_user)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_goal` ADD CONSTRAINT ck_calorie_goal_mode CHECK ((mode = 'computed' AND manual_kcal IS NULL) OR (mode = 'manual' AND manual_kcal IS NOT NULL AND manual_kcal BETWEEN 1200 AND 6000))"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `calorie_goal` ADD CONSTRAINT ck_calorie_goal_grams CHECK (protein_g_target BETWEEN 0 AND 1000 AND carbs_g_target BETWEEN 0 AND 1000 AND fat_g_target BETWEEN 0 AND 1000)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("calorie_goal").delete()
    }
}
