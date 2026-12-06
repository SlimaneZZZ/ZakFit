import Fluent
import Foundation
import Vapor

/// /backoffice/stats : tableau de bord global, agrégats seulement (UC36)
struct AdminStatsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.get("stats", use: show)
    }

    // MARK: - Fonctions backoffice seules

    /// UC36, US33, RG45, RG47, RG52, RG53. `from` et `to` obligatoires (jours UTC, 366 jours au plus, fin après le
    /// début), `granularity` facultatif (week par défaut).
    @Sendable
    func show(req: Request) async throws -> AdminStatsResponseDTO {
        guard let from = try req.queryLocalDate("from"), let to = try req.queryLocalDate("to") else {
            throw StatsError.rangeRequired
        }
        guard from <= to else { throw DateRangeError.order }
        guard from.days(to: to) < 366 else { throw DateRangeError.tooLong }
        var granularity = StatsGranularity.week
        if let raw = req.queryText("granularity") {
            guard let value = StatsGranularity(rawValue: raw) else { throw StatsError.invalidGranularity }
            granularity = value
        }
        return try await AdminStatsService.stats(from: from, to: to, granularity: granularity,
                                                 now: req.application.clock.now(), on: req.db)
    }
}
