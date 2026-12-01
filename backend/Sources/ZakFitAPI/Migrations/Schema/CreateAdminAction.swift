// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateAdminAction: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("admin_action")
            .field("id_admin_action", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("action", .custom(#"ENUM('block','suspend','reactivate','delete_user','create','update','archive','delete') NOT NULL"#))
            .field("target_kind", .custom(#"ENUM('user','food','activity_type') NOT NULL"#))
            .field("target_id", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("performed_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_admin_action")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `admin_action` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `admin_action` ADD CONSTRAINT fk_admin_action_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE RESTRICT"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("admin_action").delete()
    }
}
