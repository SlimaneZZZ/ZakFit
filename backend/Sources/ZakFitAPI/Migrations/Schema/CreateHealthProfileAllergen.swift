// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateHealthProfileAllergen: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("health_profile_allergen")
            .field("id_health_profile", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("id_allergen", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_health_profile", "id_allergen")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile_allergen` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile_allergen` ADD CONSTRAINT fk_health_profile_allergen_health_profile FOREIGN KEY (id_health_profile) REFERENCES `health_profile` (id_health_profile) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `health_profile_allergen` ADD CONSTRAINT fk_health_profile_allergen_allergen FOREIGN KEY (id_allergen) REFERENCES `allergen` (id_allergen) ON DELETE RESTRICT"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("health_profile_allergen").delete()
    }
}
