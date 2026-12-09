// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateUser: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("user")
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("last_name", .custom(#"VARCHAR(50) NOT NULL"#))
            .field("first_name", .custom(#"VARCHAR(50) NOT NULL"#))
            .field("email", .custom(#"VARCHAR(254) NOT NULL"#))
            .field("password_hash", .custom(#"CHAR(60) NOT NULL"#))
            .field("password_changed_at", .custom(#"DATETIME(6) NULL"#))
            .field("role", .custom(#"ENUM('user','admin') NOT NULL DEFAULT 'user'"#))
            .field("status", .custom(#"ENUM('active','blocked','suspended') NOT NULL DEFAULT 'active'"#))
            .field("blocked_until", .custom(#"DATETIME(6) NULL"#))
            .field("adult_declared_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("time_zone", .custom(#"VARCHAR(64) NOT NULL DEFAULT 'Europe/Paris'"#))
            .field("created_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("updated_at", .custom(#"DATETIME(6) NOT NULL"#))
            .compositeIdentifier(over: "id_user")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `user` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `user` ADD CONSTRAINT uq_user_email UNIQUE (email)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `user` ADD CONSTRAINT ck_user_blocked_until CHECK (status = 'blocked' OR blocked_until IS NULL)"#)).run()
        try await sql.raw(SQLQueryString(#"CREATE INDEX ix_user_created ON `user` (created_at)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("user").delete()
    }
}
