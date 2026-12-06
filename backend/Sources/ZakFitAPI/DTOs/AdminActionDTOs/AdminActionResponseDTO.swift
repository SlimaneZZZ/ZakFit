import Foundation
import Vapor

/// Une ligne du journal d'administration (schéma AdminAction, RG48) : ni nom ni email de la cible
struct AdminActionResponseDTO: Content {
    let id: UUID
    let action: AdminActionKind
    let targetKind: AdminTargetKind
    let targetID: UUID
    let performedAt: Date
    let adminID: UUID
    let adminFirstName: String
    let adminLastName: String
}
