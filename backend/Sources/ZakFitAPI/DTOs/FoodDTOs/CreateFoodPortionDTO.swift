import Foundation
import Vapor

/// Une unité d'un aliment (RG20). Aliment personnalisé : `labelEn` vide reprend `labelFr` (RG49).
/// Aliment de base (back-office) : `labelEn` obligatoire. `provenance` est réservée au back-office : l'app l'ignore.
struct CreateFoodPortionDTO: Content {
    let labelFr: String
    let labelEn: String?
    let grams: Decimal
    let provenance: String?
}
