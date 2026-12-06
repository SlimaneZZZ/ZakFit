import Fluent
import Foundation
import Vapor

/// /appios/calorie-goal : objectif calorique, cible effective et versions (UC20, UC24)
struct CalorieGoalController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let goal = routes.grouped("calorie-goal")
        goal.get(use: show)
        goal.put(use: save)
        goal.get("history", use: history)
    }

    // MARK: - Fonctions appios seules

    /// UC20, US18, RG34 à RG36, RG12. 404 tant qu'aucun objectif n'est défini.
    @Sendable
    func show(req: Request) async throws -> CalorieGoalResponseDTO {
        let user = try req.auth.require(User.self)
        return try await GoalService.show(user: user, now: req.application.clock.now(), on: req.db)
    }

    /// UC20, US18, RG34 à RG36, RG52. Crée ou modifie l'objectif ; 200 dans les deux cas (contrat).
    @Sendable
    func save(req: Request) async throws -> CalorieGoalResponseDTO {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(SaveCalorieGoalDTO.self)
        return try await GoalService.save(dto, user: user, now: req.application.clock.now(), on: req.db)
    }

    /// UC20, UC24, RG11, RG52. Plage facultative, sans limite de durée.
    @Sendable
    func history(req: Request) async throws -> [CalorieTargetVersionDTO] {
        let user = try req.auth.require(User.self)
        let from = try req.queryLocalDate("from")
        let to = try req.queryLocalDate("to")
        if let from, let to, to < from { throw DateRangeError.order }
        return try await GoalService.history(user: user, from: from, to: to, on: req.db)
    }
}
