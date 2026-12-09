import Fluent
import Gatekeeper
import JWT
import Vapor

/// /appios/profile : le compte de l'utilisateur lu dans le jeton, jamais d'après l'URL (RG09)
struct ProfileController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let profile = routes.grouped("profile")
        profile.get(use: show)
        profile.patch(use: update)
        profile.patch("time-zone", use: updateTimeZone)
        // Les routes qui vérifient le mot de passe : 10 essais par heure et par compte
        let passwordChecked = profile.grouped(GatekeeperMiddleware(
            config: .init(maxRequests: 10, per: .hour), keyMaker: AccountKeyMaker(), error: AccessError.tooManyRequests))
        passwordChecked.delete(use: delete)
        passwordChecked.patch("password", use: updatePassword)
    }

    // MARK: - Fonctions appios seules

    /// UC05, US04
    @Sendable
    func show(req: Request) async throws -> ProfileResponseDTO {
        let user = try req.auth.require(User.self)
        return try await ProfileResponseDTO.make(for: user, on: req.db)
    }

    /// UC05, US04. Nom, prénom ou email ; un nouvel email reste unique (RG01).
    @Sendable
    func update(req: Request) async throws -> ProfileResponseDTO {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(UpdateProfileDTO.self)
        guard dto.lastName != nil || dto.firstName != nil || dto.email != nil else { throw UsersError.emptyUpdate }

        if let lastName = dto.lastName { user.lastName = try AccountRules.name(lastName, field: "nom") }
        if let firstName = dto.firstName { user.firstName = try AccountRules.name(firstName, field: "prénom") }
        if let raw = dto.email {
            let email = try AccountRules.normalizedEmail(raw)
            if email != user.email {
                let taken = try await User.query(on: req.db)
                    .filter(\.$email == email)
                    .filter(\.$id != user.requireID())
                    .count()
                guard taken == 0 else { throw UsersError.takenEmail }
                user.email = email
            }
        }
        user.updatedAt = req.application.clock.now()
        do {
            try await user.save(on: req.db)
        } catch where AccountRules.isDuplicateEmail(error) {
            throw UsersError.takenEmail
        }
        return try await ProfileResponseDTO.make(for: user, on: req.db)
    }

    /// UC07, US07, RG43. Mot de passe incorrect : 400, pour que l'app ne le prenne pas pour un jeton expiré.
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(PasswordConfirmationDTO.self)
        guard try await req.password.async.verify(dto.password, created: user.passwordHash) else {
            throw UsersError.wrongPassword
        }
        // RG07, RG48 : un administrateur ne se supprime pas lui-même
        guard user.role != .admin else { throw UsersError.adminCannotDeleteSelf }
        try await AccountDeletionService.delete(userID: user.requireID(), on: req.db)
        return .noContent
    }

    /// UC05, US04. Les jetons émis avant ce changement sont refusés (401, RG08, AccountStatusMiddleware) :
    /// les autres appareils reviennent à la connexion. Celui-ci reçoit un nouveau jeton, comme à la connexion.
    @Sendable
    func updatePassword(req: Request) async throws -> LoginResponseDTO {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(UpdatePasswordDTO.self)
        guard try await req.password.async.verify(dto.currentPassword, created: user.passwordHash) else {
            throw UsersError.wrongPassword
        }
        try AccountRules.checkPassword(dto.newPassword, confirmation: dto.newPasswordConfirmation)
        user.passwordHash = try await req.password.async.hash(dto.newPassword)
        // Lu après le hachage (long) : un jeton émis pendant ce temps avec l'ancien mot de passe est révoqué aussi
        let now = req.application.clock.now()
        user.passwordChangedAt = now
        user.updatedAt = now
        try await user.save(on: req.db)
        // Émis au même instant que password_changed_at : la comparaison à la seconde l'accepte
        let payload = UserPayload(userID: try user.requireID(), issuedAt: now)
        let token = try req.jwt.sign(payload)
        return LoginResponseDTO(token: token, expiresAt: payload.exp.value,
                                user: try await ProfileResponseDTO.make(for: user, on: req.db))
    }

    /// UC05, RG23, RG38
    @Sendable
    func updateTimeZone(req: Request) async throws -> ProfileResponseDTO {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(UpdateTimeZoneDTO.self)
        user.timeZone = try AccountRules.timeZone(dto.timeZone)
        user.updatedAt = req.application.clock.now()
        try await user.save(on: req.db)
        return try await ProfileResponseDTO.make(for: user, on: req.db)
    }
}
