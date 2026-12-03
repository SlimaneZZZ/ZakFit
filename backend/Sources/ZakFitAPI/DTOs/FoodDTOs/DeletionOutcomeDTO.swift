import Foundation
import Vapor

/// Résultat d'une suppression qui devient un archivage si l'élément est déjà utilisé (RG22, RG46)
struct DeletionOutcomeDTO: Content {
    enum Outcome: String, Codable, Sendable {
        case deleted, archived
    }

    let id: UUID
    let outcome: Outcome
}
