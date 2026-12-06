import Fluent
import Foundation

/// Table `admin_action` (RG48) : qui a fait quoi, sur quelle cible, et quand. Ni nom ni email de la cible.
/// `target_id` n'a pas de clé étrangère : la ligne survit à la suppression de la cible. `id_user` (l'administrateur)
/// est en RESTRICT : un compte qui a un journal ne se supprime pas.
final class AdminAction: Model, @unchecked Sendable {
    static let schema = "admin_action"

    @ID(custom: "id_admin_action", generatedBy: .user)
    var id: UUID?

    @Field(key: "action")
    var action: AdminActionKind

    @Field(key: "target_kind")
    var targetKind: AdminTargetKind

    @Field(key: "target_id")
    var targetID: UUID

    @Field(key: "performed_at")
    var performedAt: Date

    @Field(key: "id_user")
    var adminID: UUID

    init() {}

    init(action: AdminActionKind, targetKind: AdminTargetKind, targetID: UUID, adminID: UUID, now: Date) {
        self.id = UUID()
        self.action = action
        self.targetKind = targetKind
        self.targetID = targetID
        self.performedAt = now
        self.adminID = adminID
    }
}
