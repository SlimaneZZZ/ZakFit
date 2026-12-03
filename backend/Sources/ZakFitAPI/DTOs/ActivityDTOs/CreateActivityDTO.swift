import Foundation
import Vapor

/// `performedOn` n'est jamais lu : l'API le calcule (RG38). `kcal` vide demande l'estimation (RG31).
struct CreateActivityDTO: Content {
    let activityTypeID: UUID
    let performedAt: Date
    let durationMin: Int
    let kcal: Decimal?
    /// Objet écrit par ZakFit dans Santé (RG33) ; la séance garde `source = manual`
    let healthUUID: UUID?
}
