// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateMuscleGroup: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("muscle_group")
            .field("id_muscle_group", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("code", .custom(#"VARCHAR(30) NOT NULL"#))
            .field("name_fr", .custom(#"VARCHAR(60) NOT NULL"#))
            .field("name_en", .custom(#"VARCHAR(60) NOT NULL"#))
            .compositeIdentifier(over: "id_muscle_group")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `muscle_group` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `muscle_group` ADD CONSTRAINT uq_muscle_group_code UNIQUE (code)"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("muscle_group").delete()
    }
}
