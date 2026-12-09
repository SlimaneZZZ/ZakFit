import Fluent
import Foundation
import JWT
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Jeton révoqué au changement de mot de passe (RG08, constat I1 du contrôle de sécurité du 09/12).
// Ces tests font partie de la suite « Socle avec base de test » : une seule suite touche la base à la fois.
extension ZakFitAPITests {
    /// Statut de GET /appios/profile avec ce jeton
    func profileStatus(_ app: Application, token: String) async throws -> HTTPStatus {
        var status: HTTPStatus?
        try await app.testing().test(.GET, "appios/profile", beforeRequest: { req in
            req.headers.bearerAuthorization = .init(token: token)
        }, afterResponse: { status = $0.status })
        return try #require(status)
    }

    @Test("Changement de mot de passe : nouveau jeton renvoyé, jetons émis avant refusés (401), autres comptes intacts")
    func passwordChangeRevokesOlderTokens() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "change@example.com")
            let other = try await makeUser(app, email: "voisin@example.com")
            // Appareil qui change le mot de passe, connecté depuis une heure ; deuxième appareil connecté la seconde
            // d'avant ; jeton émis dans la même seconde que le changement ; compte voisin connecté il y a 6 jours
            let changingDevice = try token(app, for: user, issuedAt: Self.now.addingTimeInterval(-3600))
            let secondDevice = try token(app, for: user, issuedAt: Self.now.addingTimeInterval(-1))
            let sameSecond = try token(app, for: user, issuedAt: Self.now)
            let neighbour = try token(app, for: other, issuedAt: Self.now.addingTimeInterval(-6 * 24 * 3600))
            for value in [changingDevice, secondDevice, sameSecond, neighbour] {
                #expect(try await profileStatus(app, token: value) == .ok)
            }

            // Le changement a lieu 0,75 s après Self.now : même seconde que `sameSecond`
            let changedAt = Self.now.addingTimeInterval(0.75)
            app.clock = FixedClock(instant: changedAt)
            var response: LoginResponseDTO?
            try await app.testing(method: .running(port: 0)).test(.PATCH, "appios/profile/password", beforeRequest: { req in
                json(&req, #"{"currentPassword":"ZakFit2026","newPassword":"Muscu2027","newPasswordConfirmation":"Muscu2027"}"#,
                     token: changingDevice)
            }, afterResponse: { res in
                #expect(res.status == .ok)
                #expect(!res.body.string.contains("password"))
                response = try res.content.decode(LoginResponseDTO.self)
            })
            let body = try #require(response)
            // Même forme que la connexion : jeton, expiration à 7 jours, profil
            #expect(abs(body.expiresAt.timeIntervalSince(changedAt.addingTimeInterval(UserPayload.lifetime))) < 1)
            #expect(body.user.email == "change@example.com")
            let claims = try self.claims(of: body.token)
            #expect(Set(claims.keys) == ["sub", "exp", "iat"])
            #expect(claims["sub"] as? String == user.id?.uuidString)
            #expect((claims["iat"] as? NSNumber)?.doubleValue == changedAt.timeIntervalSince1970)

            let saved = try #require(try await User.find(user.id, on: app.db))
            #expect(abs((saved.passwordChangedAt ?? .distantPast).timeIntervalSince(changedAt)) < 0.001)
            #expect(abs(saved.updatedAt.timeIntervalSince(changedAt)) < 0.001)
            #expect(try app.password.verify("Muscu2027", created: saved.passwordHash))

            // Les jetons émis avant la seconde du changement sont refusés, avec le message de session expirée
            for (label, value) in [("appareil qui a changé", changingDevice), ("deuxième appareil", secondDevice)] {
                try await app.testing().test(.GET, "appios/profile", beforeRequest: { req in
                    req.headers.bearerAuthorization = .init(token: value)
                }, afterResponse: { res in
                    #expect(res.status == .unauthorized, "\(label)")
                    #expect(reason(res) == "Session expirée. Reconnecte-toi.", "\(label)")
                })
            }
            // L'ancien jeton ne peut pas non plus rechanger le mot de passe
            try await app.testing().test(.PATCH, "appios/profile/password", beforeRequest: { req in
                json(&req, #"{"currentPassword":"Muscu2027","newPassword":"Velo20280","newPasswordConfirmation":"Velo20280"}"#,
                     token: changingDevice)
            }, afterResponse: { #expect($0.status == .unauthorized) })
            // Le nouveau jeton, le jeton de la même seconde et celui du compte voisin restent valables
            #expect(try await profileStatus(app, token: body.token) == .ok)
            #expect(try await profileStatus(app, token: sameSecond) == .ok)
            #expect(try await profileStatus(app, token: neighbour) == .ok)
            #expect(try await User.find(other.id, on: app.db)?.passwordChangedAt == nil)

            // Une connexion avec le nouveau mot de passe, une seconde plus tard, donne un jeton valable
            app.clock = FixedClock(instant: Self.now.addingTimeInterval(2))
            var loginToken: String?
            try await app.testing(method: .running(port: 0)).test(.POST, "auth/login", beforeRequest: { req in
                json(&req, #"{"email":"change@example.com","password":"Muscu2027"}"#)
            }, afterResponse: { res in
                #expect(res.status == .ok)
                loginToken = try? res.content.decode(LoginResponseDTO.self).token
            })
            #expect(try await profileStatus(app, token: try #require(loginToken)) == .ok)
        }
    }

    @Test("Jeton sans date d'émission (émis avant le 09/12) : 401, sans rien changer en base")
    func tokenWithoutIssuedAtIsRefused() async throws {
        try await withAuthApp { app in
            app.backoffice().get("ping") { _ in "pong" }
            let user = try await makeUser(app, email: "ancien@example.com")
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let expired = try await makeUser(app, email: "e@example.com", status: .blocked, blockedUntil: Self.now.addingTimeInterval(-1))
            func legacyToken(_ account: User) throws -> String {
                var payload = UserPayload(userID: try account.requireID(), issuedAt: Self.now)
                payload.iat = nil
                return try app.jwt.signers.sign(payload)
            }
            #expect(Set(try claims(of: try legacyToken(user)).keys) == ["sub", "exp"])
            let checks: [(User, String)] = [(user, "appios/profile"), (admin, "backoffice/ping"), (expired, "appios/profile")]
            for (account, path) in checks {
                let value = try legacyToken(account)
                try await app.testing().test(.GET, path, beforeRequest: { req in
                    req.headers.bearerAuthorization = .init(token: value)
                }, afterResponse: { res in
                    #expect(res.status == .unauthorized, "\(account.email) \(path)")
                    #expect(reason(res) == "Session expirée. Reconnecte-toi.")
                })
            }
            // Le jeton refusé n'a pas levé le blocage échu
            #expect(try await User.find(expired.id, on: app.db)?.status == .blocked)
            // Le même compte, avec un jeton qui porte iat, passe
            #expect(try await profileStatus(app, token: try token(app, for: user)) == .ok)
        }
    }

    @Test("Changement de mot de passe refusé (actuel faux, nouveau trop faible, confirmation) : 400, rien n'est écrit")
    func refusedPasswordChangeWritesNothing() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "refus@example.com")
            let before = try #require(try await User.find(user.id, on: app.db))
            let t = try token(app, for: user, issuedAt: Self.now.addingTimeInterval(-3600))
            app.clock = FixedClock(instant: Self.now.addingTimeInterval(60))
            let tester = try app.testing(method: .running(port: 0))
            let bodies = [
                #"{"currentPassword":"Mauvais2026","newPassword":"Muscu2027","newPasswordConfirmation":"Muscu2027"}"#,
                #"{"currentPassword":"ZakFit2026","newPassword":"court1","newPasswordConfirmation":"court1"}"#,
                #"{"currentPassword":"ZakFit2026","newPassword":"Muscu2027","newPasswordConfirmation":"Muscu2028"}"#,
            ]
            for body in bodies {
                try await tester.test(.PATCH, "appios/profile/password", beforeRequest: { req in
                    json(&req, body, token: t)
                }, afterResponse: { res in
                    #expect(res.status == .badRequest, "\(body)")
                    #expect(!res.body.string.contains("token"), "\(body)")
                })
            }
            let after = try #require(try await User.find(user.id, on: app.db))
            #expect(after.passwordHash == before.passwordHash)
            #expect(after.passwordChangedAt == nil)
            #expect(after.updatedAt == before.updatedAt)
            // Rien n'a été révoqué : le jeton d'il y a une heure passe toujours
            #expect(try await profileStatus(app, token: t) == .ok)
        }
    }

    @Test("Migration AddUserPasswordChangedAt : ajoute la colonne à une base créée avant le 09/12, sans effet sinon")
    func passwordChangedAtMigration() async throws {
        try await withApp { app in
            let sql = app.db as! any SQLDatabase
            // Position, type et NULL autorisé : « 6 datetime(6) YES », comme dans 01-schema.sql
            func position() async throws -> String? {
                try await sql.raw("""
                    SELECT CONCAT(ORDINAL_POSITION, ' ', COLUMN_TYPE, ' ', IS_NULLABLE) AS n FROM information_schema.COLUMNS
                    WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'user' AND COLUMN_NAME = 'password_changed_at'
                    """).first()?.decode(column: "n", as: String.self)
            }
            // Base neuve : la colonne vient de CreateUser, juste après password_hash (ordre de 01-schema.sql)
            #expect(try await position() == "6 datetime(6) YES")
            let migration = AddUserPasswordChangedAt()
            try await migration.prepare(on: app.db)
            #expect(try await position() == "6 datetime(6) YES")
            // Base d'avant le 09/12 : la colonne manque, la migration l'ajoute au même endroit
            try await sql.raw("ALTER TABLE `user` DROP COLUMN password_changed_at").run()
            #expect(try await position() == nil)
            try await migration.prepare(on: app.db)
            #expect(try await position() == "6 datetime(6) YES")
            // L'annulation ne retire rien : la colonne appartient au schéma de CreateUser
            try await migration.revert(on: app.db)
            #expect(try await position() == "6 datetime(6) YES")
        }
    }

    @Test("Révocation comparée à la seconde : même seconde acceptée, seconde d'avant refusée")
    func revocationComparesWholeSeconds() {
        let changedAt = Self.now.addingTimeInterval(0.75)
        #expect(!AccountStatusMiddleware.isIssued(Self.now, before: changedAt))
        #expect(!AccountStatusMiddleware.isIssued(changedAt, before: changedAt))
        #expect(!AccountStatusMiddleware.isIssued(Self.now.addingTimeInterval(5), before: changedAt))
        #expect(AccountStatusMiddleware.isIssued(Self.now.addingTimeInterval(-0.25), before: changedAt))
        #expect(AccountStatusMiddleware.isIssued(Self.now.addingTimeInterval(-3600), before: changedAt))
    }
}
