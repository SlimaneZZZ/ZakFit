import Foundation
import Vapor

/// Énergie active d'un jour local, importée de Santé (schéma DailyActiveEnergy, RG40)
struct DailyActiveEnergyResponseDTO: Content {
    let id: UUID
    let day: LocalDate
    let kcal: Decimal
    let importedAt: Date
}
