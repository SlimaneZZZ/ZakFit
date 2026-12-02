import Fluent
import Vapor

/// /appios/health-profile : données de santé, seulement avec un consentement actif (RG10)
struct HealthProfileController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let profile = routes.grouped("health-profile")
        profile.get(use: show)
        profile.patch(use: update)
    }

    // MARK: - Fonctions appios seules

    /// UC05, US04
    @Sendable
    func show(req: Request) async throws -> HealthProfileResponseDTO {
        let user = try req.auth.require(User.self)
        return try await HealthProfileService.show(user: user, now: req.application.clock.now(), on: req.db)
    }

    /// UC03, UC05, US03, US04. Contrôles RG12 à RG17 sur l'état final.
    @Sendable
    func update(req: Request) async throws -> HealthProfileResponseDTO {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(UpdateHealthProfileDTO.self)
        return try await HealthProfileService.update(dto, user: user, now: req.application.clock.now(), on: req.db)
    }
}
