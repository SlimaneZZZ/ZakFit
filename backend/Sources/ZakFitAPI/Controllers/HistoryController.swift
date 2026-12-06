import Fluent
import Foundation
import Vapor

/// /appios/history : résumés par jour, semaine ou mois, et détail d'un jour (UC24)
struct HistoryController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let history = routes.grouped("history")
        history.get(use: index)
        history.get("days", ":date", use: show)
    }

    // MARK: - Fonctions appios seules

    /// UC24, US22, RG38, RG52. `from`, `to` (366 jours au plus, fin après le début) et `groupBy` obligatoires.
    @Sendable
    func index(req: Request) async throws -> HistorySummaryResponseDTO {
        let user = try req.auth.require(User.self)
        guard let from = try req.queryLocalDate("from"), let to = try req.queryLocalDate("to") else {
            throw HistoryError.rangeRequired
        }
        guard from <= to else { throw DateRangeError.order }
        guard from.days(to: to) < 366 else { throw DateRangeError.tooLong }
        guard let raw = req.queryText("groupBy"), let groupBy = HistoryGroupBy(rawValue: raw) else {
            throw HistoryError.invalidGroupBy
        }
        return try await HistoryService.summary(user: user, from: from, to: to, groupBy: groupBy, on: req.db)
    }

    /// UC24, US22, RG10, RG40, RG52. Jour futur : 400. Le jour est toujours celui du compte du jeton (RG09).
    @Sendable
    func show(req: Request) async throws -> HistoryDayResponseDTO {
        let user = try req.auth.require(User.self)
        guard let raw = req.parameters.get("date"), let day = LocalDate(raw) else { throw RequestError.invalidDate("date") }
        guard day <= LocalDate(req.application.clock.now(), in: user.zone) else { throw HistoryError.futureDay }
        return try await HistoryService.day(day, user: user, on: req.db)
    }
}
