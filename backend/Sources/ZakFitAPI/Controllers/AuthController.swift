import Fluent
import Gatekeeper
import JWT
import SQLKit
import Vapor

/// Routes publiques /auth, freinées par Gatekeeper (essais de mots de passe en série)
struct AuthController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let auth = routes.grouped("auth")
            .grouped(GatekeeperMiddleware(error: AccessError.tooManyRequests))
        auth.post("register", use: register)
        auth.post("login", use: login)
    }

    // MARK: - Fonctions transversales (app iOS et back-office)

    /// UC01, US01. Crée un compte `user`, `active`, avec ses quatre rappels par défaut (RG42). Aucun jeton n'est renvoyé.
    @Sendable
    func register(req: Request) async throws -> Response {
        let dto = try req.content.decode(RegisterDTO.self)
        let lastName = try AccountRules.name(dto.lastName, field: "nom")
        let firstName = try AccountRules.name(dto.firstName, field: "prénom")
        let email = try AccountRules.normalizedEmail(dto.email)
        try AccountRules.checkPassword(dto.password, confirmation: dto.passwordConfirmation)
        guard dto.adultDeclared else { throw UsersError.adultDeclarationRequired }
        let timeZone = try dto.timeZone.map(AccountRules.timeZone) ?? "Europe/Paris"

        guard try await User.query(on: req.db).filter(\.$email == email).count() == 0 else {
            throw UsersError.takenEmail
        }
        let hash = try await req.password.async.hash(dto.password)
        let now = req.application.clock.now()
        let user = User(lastName: lastName, firstName: firstName, email: email, passwordHash: hash,
                        adultDeclaredAt: now, timeZone: timeZone, now: now)
        do {
            try await req.db.transaction { db in
                try await user.create(on: db)
                let sql = db as! any SQLDatabase
                let userID = try user.requireID()
                for kind in ["workout_reminder", "weigh_in_reminder", "motivation", "evening_encouragement"] {
                    try await sql.raw("""
                        INSERT INTO reminder_setting (id_reminder_setting, kind, id_user)
                        VALUES (\(bind: UUID()), \(bind: kind), \(bind: userID))
                        """).run()
                }
            }
        } catch where AccountRules.isDuplicateEmail(error) {
            throw UsersError.takenEmail
        }
        let profile = try await ProfileResponseDTO.make(for: user, on: req.db)
        return try await profile.encodeResponse(status: .created, for: req)
    }

    /// UC02, UC30, US02. Le mot de passe est vérifié avant le statut, pour qu'un 403 ne révèle jamais
    /// qu'un email existe (RG04). Le back-office utilise la même route et contrôle `user.role`.
    @Sendable
    func login(req: Request) async throws -> LoginResponseDTO {
        let dto = try req.content.decode(LoginDTO.self)
        let timeZone = try dto.timeZone.map(AccountRules.timeZone)
        let email = dto.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        guard let found = try await User.query(on: req.db).filter(\.$email == email).first() else {
            // Même travail qu'avec un compte existant (un hachage coûte autant qu'une vérification, au même coût
            // que la configuration), pour ne pas révéler l'email par le temps de réponse (RG04)
            _ = try? await req.password.async.hash(dto.password)
            throw UsersError.invalidCredentials
        }
        guard try await req.password.async.verify(dto.password, created: found.passwordHash) else {
            throw UsersError.invalidCredentials
        }

        let now = req.application.clock.now()
        let user: User
        if found.status == .blocked, let until = found.blockedUntil, until <= now {
            // Même levée conditionnelle que AccountStatusMiddleware : une suspension simultanée n'est pas écrasée
            guard let reread = try await User.liftExpiredBlock(userID: try found.requireID(), now: now, on: req.db) else {
                throw UsersError.invalidCredentials
            }
            user = reread
        } else {
            user = found
        }
        if let error = user.accessError {
            throw error
        }
        var changed = false
        if let timeZone, timeZone != user.timeZone {
            user.timeZone = timeZone
            user.updatedAt = now
            changed = true
        }
        let userID = try user.requireID()
        let mustSave = changed
        try await req.db.transaction { db in
            if mustSave { try await user.save(on: db) }
            // RG53 : la connexion est journalisée, sans adresse IP ni appareil
            try await (db as! any SQLDatabase).raw("""
                INSERT INTO login_event (id_login_event, logged_in_at, id_user) VALUES (\(bind: UUID()), \(bind: now), \(bind: userID))
                """).run()
        }

        let payload = UserPayload(userID: userID, issuedAt: now)
        let token = try req.jwt.sign(payload)
        return LoginResponseDTO(token: token, expiresAt: payload.exp.value,
                                user: try await ProfileResponseDTO.make(for: user, on: req.db))
    }

}
