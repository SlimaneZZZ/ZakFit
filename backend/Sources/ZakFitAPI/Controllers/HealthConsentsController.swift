import Fluent
import Vapor

/// /appios/health-consents : consentement RGPD article 9 (RG10, RG11)
struct HealthConsentsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let consents = routes.grouped("health-consents")
        consents.get(use: index)
        consents.post(use: grant)
        consents.patch("withdraw", use: withdraw)
    }

    // MARK: - Fonctions appios seules

    /// UC04, UC28. Du plus récent au plus ancien ; l'historique est gardé après un retrait (RGPD article 7).
    @Sendable
    func index(req: Request) async throws -> [HealthConsentResponseDTO] {
        let user = try req.auth.require(User.self)
        return try await HealthConsent.query(on: req.db)
            .filter(\.$userID == user.requireID())
            .sort(\.$grantedAt, .descending)
            .all()
            .map(HealthConsentResponseDTO.init)
    }

    /// UC04, US03, RG10. Un seul consentement actif : 409 s'il en existe déjà un.
    @Sendable
    func grant(req: Request) async throws -> Response {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(GrantHealthConsentDTO.self)
        guard dto.accepted else { throw HealthError.consentNotAccepted }
        let version = dto.textVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...20).contains(version.unicodeScalars.count) else { throw HealthError.invalidTextVersion }
        let consent = try await ConsentService.grant(textVersion: version, user: user,
                                                     now: req.application.clock.now(), on: req.db)
        return try await HealthConsentResponseDTO(consent).encodeResponse(status: .created, for: req)
    }

    /// UC28, US05, RG11. 409 s'il n'y a pas de consentement actif.
    @Sendable
    func withdraw(req: Request) async throws -> WithdrawHealthConsentResponseDTO {
        let user = try req.auth.require(User.self)
        return try await ConsentService.withdraw(user: user, now: req.application.clock.now(), on: req.db)
    }
}
