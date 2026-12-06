import Fluent
import Foundation
import Vapor

/// /appios/activity-goals : objectifs d'activité et leurs versions (UC21, RG37)
struct ActivityGoalsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let goals = routes.grouped("activity-goals")
        goals.get(use: index)
        goals.post(use: create)
        goals.patch(":activityGoalID", use: update)
        goals.delete(":activityGoalID", use: delete)
    }

    // MARK: - Fonctions appios seules

    /// UC21, US19, RG37. Les objectifs en cours ; `includeClosed=true` ajoute les versions closes.
    @Sendable
    func index(req: Request) async throws -> [ActivityGoalResponseDTO] {
        let user = try req.auth.require(User.self)
        let includeClosed = try req.queryBool("includeClosed", default: false)
        return try await ActivityGoalService.list(user: user, includeClosed: includeClosed, on: req.db)
    }

    /// UC21, US19, RG37. 201 ; même trio en cours : 409 ; catégorie inconnue : 404.
    @Sendable
    func create(req: Request) async throws -> Response {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(CreateActivityGoalDTO.self)
        let goal = try await ActivityGoalService.create(dto, user: user, now: req.application.clock.now(), on: req.db)
        return try await goal.encodeResponse(status: .created, for: req)
    }

    /// UC21, RG09, RG37. Nouvelle version renvoyée ; objectif déjà clos : 409.
    @Sendable
    func update(req: Request) async throws -> ActivityGoalResponseDTO {
        let user = try req.auth.require(User.self)
        let goalID = try req.uuidParameter("activityGoalID")
        let dto = try req.content.decode(UpdateActivityGoalDTO.self)
        return try await ActivityGoalService.update(goalID: goalID, dto, user: user, now: req.application.clock.now(), on: req.db)
    }

    /// UC21, RG09, RG37. Objectif clos, ou supprimé s'il a commencé le jour même ; 204 dans les deux cas.
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let user = try req.auth.require(User.self)
        try await ActivityGoalService.delete(goalID: try req.uuidParameter("activityGoalID"), user: user,
                                             now: req.application.clock.now(), on: req.db)
        return .noContent
    }
}
