// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateHealthConsent: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("health_consent")
            .field("id_health_consent", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("text_version", .custom(#"VARCHAR(20) NOT NULL"#))
            .field("granted_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("withdrawn_at", .custom(#"DATETIME(6) NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("active_flag", .custom(#"TINYINT AS (IF(withdrawn_at IS NULL, 1, NULL)) PERSISTENT"#))
            .compositeIdentifier(over: "id_health_consent")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_consent` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_consent` ADD CONSTRAINT fk_health_consent_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_consent` ADD CONSTRAINT ck_health_consent_dates CHECK (withdrawn_at IS NULL OR withdrawn_at >= granted_at)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_consent` ADD CONSTRAINT uq_health_consent_active UNIQUE (id_user, active_flag)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("health_consent").delete()
    }
}
