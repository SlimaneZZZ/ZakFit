import Foundation
import Vapor

/// Pesée saisie dans l'app (schéma CreateWeighInRequest)
struct CreateWeighInDTO: Content {
    let weighedOn: LocalDate
    let weightKg: Decimal
    /// Objet écrit par ZakFit dans Santé, pour ne pas le réimporter (RG33)
    let healthUUID: UUID?
    /// Confirmation du remplacement de la pesée du jour (RG39), faux par défaut
    let replaceExisting: Bool?
}
