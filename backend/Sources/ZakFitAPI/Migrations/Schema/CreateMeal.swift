// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateMeal: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("meal")
            .field("id_meal", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("meal_type", .custom(#"ENUM('breakfast','lunch','dinner','snack') NOT NULL"#))
            .field("eaten_on", .custom(#"DATE NOT NULL"#))
            .field("origin", .custom(#"ENUM('manual','favorite','photo') NOT NULL DEFAULT 'manual'"#))
            .field("created_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("updated_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_meal")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `meal` ADD CONSTRAINT fk_meal_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"CREATE INDEX ix_meal_user_day ON `meal` (id_user, eaten_on)"#)).run()
        try await sql.raw(SQLQueryString(#"CREATE INDEX ix_meal_day_type ON `meal` (eaten_on, meal_type)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("meal").delete()
    }
}
