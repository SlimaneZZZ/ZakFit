import Fluent
import Foundation
import Vapor

/// /appios/activities : séances de l'utilisateur, estimation par MET et import de Santé (UC08 à UC11, UC26)
struct ActivitiesController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let activities = routes.grouped("activities")
        activities.get(use: index)
        activities.post(use: create)
        activities.post("estimate", use: estimate)
        activities.on(.POST, "import", body: .collect(maxSize: HealthImportBody.maxSize), use: importWorkouts)
        activities.get(":activityID", use: show)
        activities.patch(":activityID", use: update)
        activities.delete(":activityID", use: delete)
    }

    // MARK: - Fonctions appios seules

    /// UC10, US09, RG31, RG32, RG38. Filtres combinables, tri par liste blanche, page demandée seulement.
    @Sendable
    func index(req: Request) async throws -> PageDTO<ActivityResponseDTO> {
        let user = try req.auth.require(User.self)
        func uuid(_ name: String) throws -> UUID? {
            guard let raw = req.queryText(name) else { return nil }
            guard let id = UUID(uuidString: raw) else { throw RequestError.invalidID(name) }
            return id
        }
        var minDuration: Int?
        if let raw = req.queryText("minDuration") {
            guard let value = Int(raw), (1...600).contains(value) else { throw ActivitiesError.invalidMinDuration }
            minDuration = value
        }
        let from = try req.queryLocalDate("from")
        let to = try req.queryLocalDate("to")
        if let from, let to, to < from { throw ActivitiesError.rangeOrder }
        var sort = ActivitySort.dateDesc
        if let raw = req.queryText("sort") {
            guard let value = ActivitySort(rawValue: raw) else { throw ActivitiesError.invalidSort }
            sort = value
        }
        var lang = FoodSearch.Lang.fr
        if let raw = req.queryText("lang") {
            guard let value = FoodSearch.Lang(rawValue: raw) else { throw RequestError.invalidLang }
            lang = value
        }
        let (page, per) = try req.pageRequest()
        let filter = ActivityFilter(activityTypeID: try uuid("activityTypeID"), activityCategoryID: try uuid("activityCategoryID"),
                                    minDuration: minDuration, from: from, to: to, sort: sort, lang: lang, page: page, per: per)
        return try await ActivityService.list(filter, user: user, on: req.db)
    }

    /// UC08, UC09, US08, RG29 à RG31, RG33, RG38
    @Sendable
    func create(req: Request) async throws -> Response {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(CreateActivityDTO.self)
        let activity = try await ActivityService.create(dto, user: user, now: req.application.clock.now(), on: req.db)
        return try await activity.encodeResponse(status: .created, for: req)
    }

    /// UC09, RG10, RG12, RG31. Rien n'est enregistré.
    @Sendable
    func estimate(req: Request) async throws -> ActivityEstimateResponseDTO {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(EstimateActivityDTO.self)
        return try await ActivityService.estimate(dto, user: user, now: req.application.clock.now(), on: req.db)
    }

    /// UC26, US24, RG10, RG30, RG31, RG33. Un élément invalide ne fait pas échouer le lot.
    @Sendable
    func importWorkouts(req: Request) async throws -> ActivityImportResultDTO {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(ImportHealthActivitiesDTO.self)
        return try await ActivityService.importWorkouts(dto, user: user, now: req.application.clock.now(), on: req.db)
    }

    /// UC10, UC11, RG09. Une séance d'un autre, ou ignorée, répond 404.
    @Sendable
    func show(req: Request) async throws -> ActivityResponseDTO {
        let user = try req.auth.require(User.self)
        return try await ActivityService.show(activityID: try req.uuidParameter("activityID"), user: user, on: req.db)
    }

    /// UC11, US10, RG29 à RG31, RG38. Champs absents inchangés.
    @Sendable
    func update(req: Request) async throws -> ActivityResponseDTO {
        let user = try req.auth.require(User.self)
        let activityID = try req.uuidParameter("activityID")
        let dto = try req.content.decode(UpdateActivityDTO.self)
        return try await ActivityService.update(activityID: activityID, dto, user: user, now: req.application.clock.now(), on: req.db)
    }

    /// UC11, US10, RG33. Séance saisie supprimée, séance importée ignorée ; 204 dans les deux cas.
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let user = try req.auth.require(User.self)
        try await ActivityService.delete(activityID: try req.uuidParameter("activityID"), user: user,
                                         now: req.application.clock.now(), on: req.db)
        return .noContent
    }
}
