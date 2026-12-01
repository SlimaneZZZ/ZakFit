// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateHealthProfile: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("health_profile")
            .field("id_health_profile", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("birth_year", .custom(#"SMALLINT NULL"#))
            .field("sex", .custom(#"ENUM('female','male') NULL"#))
            .field("height_cm", .custom(#"SMALLINT NULL"#))
            .field("activity_level", .custom(#"ENUM('low','moderate','active','very_active') NULL"#))
            .field("goal_orientation", .custom(#"ENUM('lose','maintain','gain') NULL"#))
            .field("meat_preference", .custom(#"ENUM('standard','halal','kosher','no_pork') NULL"#))
            .field("is_vegetarian", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("is_vegan", .custom(#"BOOLEAN NOT NULL DEFAULT FALSE"#))
            .field("updated_at", .custom(#"DATETIME(6) NOT NULL"#))
            .field("id_user", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_health_profile")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile` ADD CONSTRAINT fk_health_profile_user FOREIGN KEY (id_user) REFERENCES `user` (id_user) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile` ADD CONSTRAINT uq_health_profile_id_user UNIQUE (id_user)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile` ADD CONSTRAINT ck_health_profile_height CHECK (height_cm IS NULL OR height_cm BETWEEN 100 AND 250)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile` ADD CONSTRAINT ck_health_profile_birth_year CHECK (birth_year IS NULL OR birth_year >= 1900)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile` ADD CONSTRAINT ck_health_profile_vegan CHECK (is_vegan = FALSE OR is_vegetarian = TRUE)"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile` ADD CONSTRAINT ck_health_profile_meat CHECK (is_vegetarian = FALSE OR meat_preference IS NULL)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("health_profile").delete()
    }
}
