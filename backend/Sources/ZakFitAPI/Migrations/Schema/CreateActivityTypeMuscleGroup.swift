// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent
import SQLKit

struct CreateActivityTypeMuscleGroup: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema("activity_type_muscle_group")
            .field("id_activity_type", .custom(#"VARBINARY(16) NOT NULL"#))
            .field("id_muscle_group", .custom(#"VARBINARY(16) NOT NULL"#))
            .compositeIdentifier(over: "id_activity_type", "id_muscle_group")
            .create()
        let sql = database as! any SQLDatabase
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_type_muscle_group` CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_type_muscle_group` ADD CONSTRAINT fk_activity_type_muscle_group_activity_type FOREIGN KEY (id_activity_type) REFERENCES `activity_type` (id_activity_type) ON DELETE CASCADE"#)).run()
        try await sql.raw(SQLQueryString(#"ALTER TABLE `activity_type_muscle_group` ADD CONSTRAINT fk_activity_type_muscle_group_muscle_group FOREIGN KEY (id_muscle_group) REFERENCES `muscle_group` (id_muscle_group) ON DELETE RESTRICT"#)).run()
    }

    func revert(on database: any Database) async throws {
        try await database.schema("activity_type_muscle_group").delete()
    }
}
