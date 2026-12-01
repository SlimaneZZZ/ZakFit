// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateActivityGoal: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("activity_goal")
            .field("id_activity_goal", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("metric", .custom(#"ENUM('sessions','minutes','kcal') NOT NULL"#))
            .field("period", .custom(#"ENUM('day','week','session') NOT NULL"#))
            .field("target_value", .custom(#"INT NOT NULL"#))
            .field("valid_from", .custom(#"DATE NOT NULL"#))
            .field("valid_to", .custom(#"DATE NULL"#))
            .field("created_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("id_activity_category", .custom(#"VARBINARY(16) NULL"#))
            .field("category_key", .custom(#"VARBINARY(16) AS (IFNULL(id_activity_category, 0x00)) PERSISTENT"#))
            .field("current_flag", .custom(#"TINYINT AS (IF(valid_to IS NULL, 1, NULL)) PERSISTENT"#))
            .compositeIdentifier(over: "id_activity_goal")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_goal` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_goal` ADD CONSTRAINT fk_activity_goal_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_goal` ADD CONSTRAINT fk_activity_goal_activity_category FOREIGN KEY (id_activity_category) REFERENCES `activity_category` (id_activity_category) ON DELETE RESTRICT"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_goal` ADD CONSTRAINT ck_activity_goal_target CHECK (target_value > 0)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_goal` ADD CONSTRAINT ck_activity_goal_session CHECK (period <> 'session' OR metric = 'kcal')"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_goal` ADD CONSTRAINT ck_activity_goal_dates CHECK (valid_to IS NULL OR valid_to >= valid_from)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_goal` ADD CONSTRAINT uq_activity_goal UNIQUE (id_user, metric, period, category_key, current_flag)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("activity_goal").delete()
    }
}
