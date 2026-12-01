import Fluent
import SQLKit
import Vapor

/// swift run ZakFitAPI seed-demo : charge les données fictives (Zak LeBoss, 18 utilisateurs, 1 administrateur)
/// depuis docs/conception/sql/03-donnees-demo.sql. À lancer sur une base migrée et sans données de démo.
/// swift run ZakFitAPI seed-demo --revert : retire ces comptes et toutes leurs données, tout ou rien.
struct SeedDemoCommand: AsyncCommand {
    struct Signature: CommandSignature {
        @Flag(name: "revert", help: "Retire les comptes de démonstration (adresses en @example.com) et leurs données.")
        var revert: Bool
    }

    var help: String { "Charge (ou retire avec --revert) les données de démonstration (03-donnees-demo.sql)." }

    func run(using context: CommandContext, signature: Signature) async throws {
        let app = context.application
        if signature.revert {
            let removed = try await Self.removeDemoAccounts(on: app.db)
            context.console.success("Données de démonstration retirées (\(removed) comptes).")
        } else {
            let path = sqlDirectory(app) + "03-donnees-demo.sql"
            try await app.db.transaction { db in
                try await SQLScript.run(file: path, on: db)
            }
            context.console.success("Données de démonstration chargées.")
        }
    }

    /// Les comptes de démo ont tous une adresse en @example.com, un domaine réservé aux exemples (RFC 2606) :
    /// aucun vrai compte ne peut en avoir une. Renvoie le nombre de comptes retirés.
    static func removeDemoAccounts(on database: any Database) async throws -> Int {
        try await database.transaction { db in
            let sql = db as! any SQLDatabase
            let demo = "SELECT id_user FROM `user` WHERE email LIKE '%@example.com'"
            let n = try await sql.raw("SELECT COUNT(*) AS n FROM `user` WHERE email LIKE '%@example.com'")
                .first()?.decode(column: "n", as: Int.self) ?? 0
            // Les lignes qui pointent vers des aliments en RESTRICT d'abord : sinon la cascade depuis `user`
            // peut tenter de supprimer un aliment personnel encore utilisé par un repas.
            try await sql.raw(SQLQueryString("DELETE mi FROM meal_item mi JOIN meal m ON m.id_meal = mi.id_meal WHERE m.id_user IN (\(unsafeRaw: demo))")).run()
            try await sql.raw(SQLQueryString("DELETE fi FROM favorite_item fi JOIN favorite_meal f ON f.id_favorite_meal = fi.id_favorite_meal WHERE f.id_user IN (\(unsafeRaw: demo))")).run()
            // Le journal d'administration est en RESTRICT pour ne jamais disparaître avec un vrai compte ;
            // pour les comptes de démo, on le retire explicitement
            try await sql.raw(SQLQueryString("DELETE FROM admin_action WHERE id_user IN (\(unsafeRaw: demo))")).run()
            // Le reste part en cascade depuis `user`
            try await sql.raw("DELETE FROM `user` WHERE email LIKE '%@example.com'").run()
            return n
        }
    }
}
