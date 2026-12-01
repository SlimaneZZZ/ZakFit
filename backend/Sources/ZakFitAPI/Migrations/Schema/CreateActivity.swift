// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateActivity: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("activity")
            .field("id_activity", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("performed_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("performed_on", .custom(#"DATE NOT NULL"#))
            .field("duration_min", .custom(#"SMALLINT NOT NULL"#))
            .field("kcal", .custom(#"DECIMAL(7,2) NULL"#))
            .field("kcal_status", .custom(#"ENUM('entered','estimated','unknown') NOT NULL"#))
            .field("source", .custom(#"ENUM('manual','health') NOT NULL DEFAULT 'manual'"#))
            .field("health_uuid", .custom(#"VARBINARY(16) NULL"#))
            .field("is_ignored", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("created_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("updated_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("id_activity_type", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_activity")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity` ADD CONSTRAINT fk_activity_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity` ADD CONSTRAINT fk_activity_activity_type FOREIGN KEY (id_activity_type) REFERENCES `activity_type` (id_activity_type) ON DELETE RESTRICT"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity` ADD CONSTRAINT uq_activity_health UNIQUE (id_user, health_uuid)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity` ADD CONSTRAINT ck_activity_duration CHECK (duration_min BETWEEN 1 AND 600)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity` ADD CONSTRAINT ck_activity_kcal CHECK (kcal IS NULL OR kcal BETWEEN 0 AND 5000)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity` ADD CONSTRAINT ck_activity_kcal_status CHECK ((kcal_status = 'unknown') = (kcal IS NULL))"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity` ADD CONSTRAINT ck_activity_health_uuid CHECK (source = 'manual' OR health_uuid IS NOT NULL)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity` ADD CONSTRAINT ck_activity_ignored CHECK (is_ignored = FALSE OR source = 'health')"#)).run()
        try await sql.raw(SQLQueryString(#"CREATE INDEX ix_activity_date ON `activity` (performed_on)"#)).run()
        try await sql.raw(SQLQueryString(#"CREATE INDEX ix_activity_user_date ON `activity` (id_user, performed_on)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("activity").delete()
    }
}
