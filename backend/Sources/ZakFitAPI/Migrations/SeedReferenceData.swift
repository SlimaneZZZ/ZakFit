import Fluent
import SQLKit

/// Charge les référentiels (allergènes, groupes, 302 aliments CIQUAL, portions, 24 activités du Compendium)
/// depuis docs/conception/sql/02-referentiels.sql, généré par le même modèle que le schéma.
struct SeedReferenceData: AsyncMigration {
    let sqlDirectory: String

    var name: String { "SeedReferenceData" }

    func prepare(on database: any Database) async throws {
        try await database.transaction { db in
            try await SQLScript.run(file: sqlDirectory + "02-referentiels.sql", on: db)
        }
    }

    /// Retire les référentiels, tout ou rien. Tant qu'un compte existe, ses repas et ses activités pointent
    /// vers ces lignes : on refuse avec un message clair, plutôt que d'échouer au milieu sur une clé étrangère.
    func revert(on database: any Database) async throws {
        try await database.transaction { db in
            let sql = db as! any SQLDatabase
            let accounts = try await sql.raw("SELECT COUNT(*) AS n FROM `user`").first()?.decode(column: "n", as: Int.self) ?? 0
            guard accounts == 0 else {
                throw SeedError.accountsStillPresent(accounts)
            }
            // Les tables enfants d'abord, à cause des clés étrangères
            for table in ["activity_type_muscle_group", "muscle_group", "activity_type", "activity_category",
                          "food_allergen", "food_portion", "food", "food_group", "allergen"] {
                try await sql.raw(SQLQueryString("DELETE FROM `\(unsafeRaw: table)`")).run()
            }
        }
    }
}

enum SeedError: Error, CustomStringConvertible {
    case accountsStillPresent(Int)

    var description: String {
        switch self {
        case .accountsStillPresent(let n):
            "La base contient encore \(n) compte(s), dont les données pointent vers les référentiels. "
                + "Retirer d'abord les données de démonstration : swift run ZakFitAPI seed-demo --revert"
        }
    }
}
