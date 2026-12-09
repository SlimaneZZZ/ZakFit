import Fluent
import SQLKit

/// Évolution du 09/12 (RG08) : ajoute `user.password_changed_at` aux bases créées avant cette colonne.
/// Écrite à la main, hors de Migrations/Schema : le modèle (modele.py) porte déjà la colonne, donc une base
/// créée depuis le 09/12 l'a reçue de CreateUser et cette migration n'y change rien (IF NOT EXISTS).
struct AddUserPasswordChangedAt: AsyncMigration {
    var name: String { "AddUserPasswordChangedAt" }

    func prepare(on database: any Database) async throws {
        try await (database as! any SQLDatabase).raw("""
            ALTER TABLE `user` ADD COLUMN IF NOT EXISTS password_changed_at DATETIME(6) NULL AFTER password_hash
            """).run()
    }

    /// Sans effet : la colonne fait partie du schéma (CreateUser), elle part avec la table.
    /// La retirer ici casserait une base créée depuis le 09/12, où elle vient de CreateUser.
    func revert(on database: any Database) async throws {}
}
