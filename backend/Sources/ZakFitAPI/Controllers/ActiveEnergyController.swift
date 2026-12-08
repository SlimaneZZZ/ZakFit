import Fluent
import Foundation
import Vapor

/// /appios/active-energy-days : énergie active importée de Santé, affichée à part (UC26, RG40)
struct ActiveEnergyController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let days = routes.grouped("active-energy-days")
        days.get(use: index)
        days.on(.POST, "import", body: .collect(maxSize: HealthImportBody.maxSize), use: importDays)
    }

    // MARK: - Fonctions appios seules

    /// UC26, RG40. Sans plage, le jour courant ; 366 jours au plus.
    @Sendable
    func index(req: Request) async throws -> [DailyActiveEnergyResponseDTO] {
        let user = try req.auth.require(User.self)
        let today = LocalDate(req.application.clock.now(), in: user.zone)
        let range = try req.dayRange(today: today, defaultDays: 1)
        return try await ActiveEnergyService.list(user: user, from: range.from, to: range.to, on: req.db)
    }

    /// UC26, US24, RG10, RG33, RG40. Un élément invalide ne fait pas échouer le lot.
    @Sendable
    func importDays(req: Request) async throws -> ActiveEnergyImportResultDTO {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(ImportActiveEnergyDTO.self)
        return try await ActiveEnergyService.importDays(dto, user: user, now: req.application.clock.now(), on: req.db)
    }
}
