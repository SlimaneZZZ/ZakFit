// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateFavoriteMeal: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("favorite_meal")
            .field("id_favorite_meal", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("name", .custom(#"VARCHAR(80) NOT NULL"#))
            .field("created_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_favorite_meal")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `favorite_meal` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `favorite_meal` ADD CONSTRAINT fk_favorite_meal_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `favorite_meal` ADD CONSTRAINT uq_favorite_meal_name UNIQUE (id_user, name)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("favorite_meal").delete()
    }
}
