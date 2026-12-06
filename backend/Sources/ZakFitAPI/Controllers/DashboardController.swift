import Fluent
import Foundation
import Vapor

/// /appios/dashboard : tout l'écran du jour en un seul appel (UC23)
struct DashboardController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.get("dashboard", use: show)
    }

    // MARK: - Fonctions appios seules

    /// UC23, US21, RG26, RG31, RG38, RG40, RG41, RG52. `date` : aujourd'hui par défaut, jamais dans le futur.
    @Sendable
    func show(req: Request) async throws -> DashboardResponseDTO {
        let user = try req.auth.require(User.self)
        let now = req.application.clock.now()
        let today = LocalDate(now, in: user.zone)
        let date = try req.queryLocalDate("date") ?? today
        guard date <= today else { throw HistoryError.futureDay }
        return try await DashboardService.show(user: user, date: date, now: now, on: req.db)
    }
}
