import Fluent
import Foundation
import SQLKit

/// Supprime un compte et toutes ses données, en une transaction (RG43).
/// Un seul service pour l'utilisateur (UC07) et, plus tard, pour l'administrateur (UC33).
enum AccountDeletionService {
    static func delete(userID: UUID, on database: any Database) async throws {
        try await database.transaction { db in
            let sql = db as! any SQLDatabase
            // RG48 : un compte qui a des actions d'administration journalisées ne se supprime pas, il se suspend.
            // Contrôlé ici, pour l'utilisateur comme pour le back-office (UC33), et aussi pour un ancien administrateur.
            let actions = try await sql.raw("SELECT COUNT(*) AS n FROM admin_action WHERE id_user = \(bind: userID)")
                .first()?.decode(column: "n", as: Int.self) ?? 0
            guard actions == 0 else { throw UsersError.hasAdminActions }
            // Les lignes de repas et de favoris d'abord : elles pointent vers des aliments en RESTRICT,
            // dont les aliments personnalisés du compte, que la cascade depuis `user` va effacer.
            try await sql.raw("""
                DELETE mi FROM meal_item mi JOIN meal m ON m.id_meal = mi.id_meal WHERE m.id_user = \(bind: userID)
                """).run()
            try await sql.raw("DELETE FROM meal WHERE id_user = \(bind: userID)").run()
            try await sql.raw("""
                DELETE fi FROM favorite_item fi JOIN favorite_meal f ON f.id_favorite_meal = fi.id_favorite_meal
                WHERE f.id_user = \(bind: userID)
                """).run()
            try await sql.raw("DELETE FROM favorite_meal WHERE id_user = \(bind: userID)").run()
            // Le reste part en cascade : aliments personnalisés et leurs portions, activités, pesées, énergie active,
            // objectifs et leur historique, profil de santé et allergènes, consentements, rappels, connexions.
            try await sql.raw("DELETE FROM `user` WHERE id_user = \(bind: userID)").run()
        }
    }
}
