import Foundation
import Vapor

/// Une ligne envoyée par le client : soit `quantityG`, soit `foodPortionID` et `portionCount` (RG20, RG24).
/// Toute valeur nutritionnelle envoyée est ignorée : l'API la calcule (RG24).
/// `id` ne sert qu'au PUT d'un repas (ligne gardée, RG25), `estimatedG` qu'à la création d'un repas photo (RG28).
struct LineInputDTO: Content {
    let id: UUID?
    let foodID: UUID
    let quantityG: Decimal?
    let foodPortionID: UUID?
    let portionCount: Decimal?
    let estimatedG: Decimal?
}
