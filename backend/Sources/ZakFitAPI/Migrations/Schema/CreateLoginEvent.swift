// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateLoginEvent: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("login_event")
            .field("id_login_event", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("logged_in_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_login_event")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `login_event` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `login_event` ADD CONSTRAINT fk_login_event_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"CREATE INDEX ix_login_event_user_date ON `login_event` (id_user, logged_in_at)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("login_event").delete()
    }
}
