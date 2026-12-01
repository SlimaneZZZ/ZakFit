// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateReminderSetting: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("reminder_setting")
            .field("id_reminder_setting", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("kind", .custom(#"ENUM('workout_reminder','weigh_in_reminder','motivation','evening_encouragement') NOT NULL"#))
            .field("is_enabled", .custom(#"BOOLEAN NOT NULL DEFAULT TRUE"#))
            .field("send_time", .custom(#"TIME NOT NULL DEFAULT '18:00:00'"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_reminder_setting")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `reminder_setting` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `reminder_setting` ADD CONSTRAINT fk_reminder_setting_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `reminder_setting` ADD CONSTRAINT uq_reminder_setting UNIQUE (id_user, kind)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("reminder_setting").delete()
    }
}
