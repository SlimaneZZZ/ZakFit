import Foundation
import Vapor

/// Une unité d'un aliment personnalisé (RG20). `labelEn` vide reprend `labelFr` (RG49).
/// `provenance` est réservé au back-office : il est ignoré ici.
struct CreateFoodPortionDTO: Content {
    let labelFr: String
    let labelEn: String?
    let grams: Decimal
}
