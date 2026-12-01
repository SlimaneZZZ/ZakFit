// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateWeighIn: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("weigh_in")
            .field("id_weigh_in", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("weighed_on", .custom(#"DATE NOT NULL"#))
            .field("weight_kg", .custom(#"DECIMAL(5,2) NULL"#))
            .field("source", .custom(#"ENUM('manual','health') NOT NULL DEFAULT 'manual'"#))
            .field("health_uuid", .custom(#"VARBINARY(16) NULL"#))
            .field("is_ignored", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("created_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_weigh_in")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `weigh_in` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `weigh_in` ADD CONSTRAINT fk_weigh_in_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `weigh_in` ADD CONSTRAINT uq_weigh_in_day UNIQUE (id_user, weighed_on)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `weigh_in` ADD CONSTRAINT ck_weigh_in_ignored CHECK (is_ignored = FALSE OR source = 'health')"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `weigh_in` ADD CONSTRAINT ck_weigh_in_weight CHECK ((is_ignored = FALSE AND weight_kg IS NOT NULL AND weight_kg BETWEEN 30 AND 300) OR (is_ignored = TRUE AND weight_kg IS NULL))"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `weigh_in` ADD CONSTRAINT ck_weigh_in_health_uuid CHECK (source = 'manual' OR health_uuid IS NOT NULL)"#)).run()
        try await sql.raw(SQLQueryString(#"CREATE INDEX ix_weigh_in_user_day ON `weigh_in` (id_user, weighed_on)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("weigh_in").delete()
    }
}
