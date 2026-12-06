import Foundation
import Vapor

/// Lot d'énergie active lue dans Santé (UC26), 1 à 400 jours
struct ImportActiveEnergyDTO: Content {
    let days: [ActiveEnergyDayInputDTO]
}

/// Un jour d'énergie active. Décodage tolérant : un élément mal formé est compté dans `rejected`.
struct ActiveEnergyDayInputDTO: Content {
    let day: LocalDate?
    /// Texte brut reçu, gardé pour la référence d'un élément refusé
    let dayText: String?
    let kcal: Decimal?

    enum CodingKeys: String, CodingKey {
        case day, kcal
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dayText = try? c.decode(String.self, forKey: .day)
        day = dayText.flatMap { LocalDate($0) }
        kcal = try? c.decode(Decimal.self, forKey: .kcal)
    }

    // Requête seulement : jamais encodé
    func encode(to encoder: any Encoder) throws {}
}

/// Résultat d'un import d'énergie active (schéma ActiveEnergyImportResult)
struct ActiveEnergyImportResultDTO: Content {
    var received: Int
    var imported = 0
    var updated = 0
    var rejected: [ImportRejectionDTO] = []

    init(received: Int) {
        self.received = received
    }
}
