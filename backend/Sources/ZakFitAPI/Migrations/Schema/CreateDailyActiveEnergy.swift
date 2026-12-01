// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateDailyActiveEnergy: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("daily_active_energy")
            .field("id_daily_active_energy", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("day", .custom(#"DATE NOT NULL"#))
            .field("kcal", .custom(#"DECIMAL(7,2) NOT NULL"#))
            .field("imported_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_daily_active_energy")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `daily_active_energy` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `daily_active_energy` ADD CONSTRAINT fk_daily_active_energy_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `daily_active_energy` ADD CONSTRAINT uq_daily_active_energy UNIQUE (id_user, day)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `daily_active_energy` ADD CONSTRAINT ck_daily_active_energy_kcal CHECK (kcal BETWEEN 0 AND 10000)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("daily_active_energy").delete()
    }
}
