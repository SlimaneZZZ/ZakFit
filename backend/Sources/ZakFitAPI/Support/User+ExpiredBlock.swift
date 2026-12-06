import Fluent
import Foundation
import SQLKit

extension User {
    /// Lève un blocage échu par un UPDATE conditionnel, puis relit le compte. Un changement de statut validé
    /// entre-temps par un administrateur (suspension, nouveau blocage) n'est jamais écrasé (relecture du 04/12, I1).
    /// Renvoie `nil` si le compte n'existe plus.
    static func liftExpiredBlock(userID: UUID, now: Date, on db: any Database) async throws -> User? {
        try await (db as! any SQLDatabase).raw("""
            UPDATE `user` SET status = 'active', blocked_until = NULL, updated_at = \(bind: now)
            WHERE id_user = \(bind: userID) AND status = 'blocked' AND blocked_until <= \(bind: now)
            """).run()
        return try await User.find(userID, on: db)
    }
}
