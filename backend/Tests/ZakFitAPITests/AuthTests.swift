import Fluent
import Foundation
import JWT
import NIOCore
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests de l'authentification et du compte (contrat memoire-claude/a-faire/contrat-auth-2026-12-02.md).
// Ils font partie de la suite « Socle avec base de test » : une seule suite touche la base à la fois.
extension ZakFitAPITests {
    /// Instant fixe des tests : mercredi 2 décembre 2026, 10 h UTC
    static let now = Date(timeIntervalSince1970: 1_796_205_600)
    static let password = "ZakFit2026"

    /// Application migrée, horloge fixe, bcrypt rapide (coût 4) pour ne pas ralentir les tests
    func withAuthApp(_ test: (Application) async throws -> ()) async throws {
        try await withApp { app in
            app.clock = FixedClock(instant: Self.now)
            app.passwords.use(.bcrypt(cost: 4))
            try await test(app)
        }
    }

    @discardableResult
    func makeUser(_ app: Application, email: String, role: UserRole = .user, status: UserStatus = .active,
                  blockedUntil: Date? = nil, password: String = ZakFitAPITests.password) async throws -> User {
        let user = User(lastName: "Test", firstName: "Compte", email: email,
                        passwordHash: try app.password.hash(password),
                        adultDeclaredAt: Self.now, timeZone: "Europe/Paris", now: Self.now)
        user.role = role
        user.status = status
        user.blockedUntil = blockedUntil
        try await user.create(on: app.db)
        return user
    }

    func token(_ app: Application, for user: User, issuedAt: Date = ZakFitAPITests.now) throws -> String {
        try app.jwt.signers.sign(UserPayload(userID: user.requireID(), issuedAt: issuedAt))
    }

    /// Contenu d'un jeton (partie centrale, en base64url), sans vérifier la signature
    func claims(of token: String) throws -> [String: Any] {
        let parts = token.split(separator: ".")
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        let data = try #require(Data(base64Encoded: payload))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func json(_ req: inout TestingHTTPRequest, _ body: String, token: String? = nil) {
        req.headers.contentType = .json
        req.body = ByteBuffer(string: body)
        if let token { req.headers.bearerAuthorization = .init(token: token) }
    }

    func count(_ app: Application, _ query: SQLQueryString) async throws -> Int {
        try await (app.db as! any SQLDatabase).raw(query).first()?.decode(column: "n", as: Int.self) ?? -1
    }

    func reason(_ res: TestingHTTPResponse) -> String {
        (try? res.content.decode(ErrorBody.self).reason) ?? ""
    }

    struct ErrorBody: Decodable {
        let reason: String
        let code: String?
        let blockedUntil: String?
    }

    /// Code lisible par la machine d'une réponse d'erreur (403 d'accès), nil s'il est absent
    func errorCode(_ res: TestingHTTPResponse) -> String? {
        try? res.content.decode(ErrorBody.self).code
    }

    /// Vrai si le corps JSON n'a pas de clé `code` ni `blockedUntil` (erreurs autres que les 403 d'accès)
    func hasNoAccessCode(_ res: TestingHTTPResponse) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any] else {
            return false
        }
        return object["code"] == nil && object["blockedUntil"] == nil
    }

    // MARK: - Inscription

    @Test("Inscription : email en minuscules, rôle user, quatre rappels, ni jeton ni hash dans la réponse")
    func registerCreatesUser() async throws {
        try await withAuthApp { app in
            try await app.testing(method: .running(port: 0)).test(.POST, "auth/register", beforeRequest: { req in
                json(&req, #"{"lastName":" LeBoss ","firstName":"Zak","email":"  Zak.Test@Example.com ","password":"ZakFit2026","passwordConfirmation":"ZakFit2026","adultDeclared":true}"#)
            }, afterResponse: { res in
                #expect(res.status == .created)
                let body = try res.content.decode(ProfileResponseDTO.self)
                #expect(body.email == "zak.test@example.com")
                #expect(body.lastName == "LeBoss")
                #expect(body.role == .user && body.status == .active)
                #expect(body.timeZone == "Europe/Paris")
                #expect(body.adultDeclaredAt == Self.now)
                #expect(!body.healthConsentActive && !body.calorieGoalDefined)
                #expect(!res.body.string.contains("password"))
                #expect(!res.body.string.contains("token"))
            })
            let id = try #require(try await User.query(on: app.db).filter(\.$email == "zak.test@example.com").first()?.requireID())
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM reminder_setting WHERE id_user = \(bind: id) AND is_enabled AND send_time = '18:00:00'") == 4)
            let hash = try #require(try await User.find(id, on: app.db)?.passwordHash)
            #expect(hash.hasPrefix("$2b$") && hash != Self.password)
        }
    }

    @Test("Inscription refusée : email déjà pris (casse comprise), RG02, confirmation, 18 ans, fuseau")
    func registerRejections() async throws {
        try await withAuthApp { app in
            try await makeUser(app, email: "pris@example.com")
            let tester = try app.testing(method: .running(port: 0))
            func register(_ fields: String) async throws -> TestingHTTPResponse {
                var result: TestingHTTPResponse?
                try await tester.test(.POST, "auth/register", beforeRequest: { req in
                    json(&req, #"{"lastName":"A","firstName":"B","adultDeclared":true,"# + fields + "}")
                }, afterResponse: { result = $0 })
                return try #require(result)
            }
            let ok = #""password":"ZakFit2026","passwordConfirmation":"ZakFit2026""#
            let taken = try await register(#""email":"PRIS@example.com","# + ok)
            #expect(taken.status == .conflict)
            #expect(reason(taken) == "Cet email est déjà utilisé.")
            // Trop court, sans chiffre, sans lettre
            for pwd in ["Zak2026", "ZakFitZakFit", "2026202620"] {
                let res = try await register(#""email":"a@example.com","password":"\#(pwd)","passwordConfirmation":"\#(pwd)""#)
                #expect(res.status == .badRequest, "\(pwd)")
            }
            // 36 « é » font 72 octets ; avec « a1 », 74 octets pour 38 caractères
            let long = String(repeating: "é", count: 36) + "a1"
            let tooLong = try await register(#""email":"a@example.com","password":"\#(long)","passwordConfirmation":"\#(long)""#)
            #expect(tooLong.status == .badRequest)
            #expect(reason(tooLong).contains("72 octets"))
            let mismatch = try await register(#""email":"a@example.com","password":"ZakFit2026","passwordConfirmation":"ZakFit2027""#)
            #expect(mismatch.status == .badRequest)
            // 26 « é » décomposés : 26 caractères pour Swift, 52 points de code pour MariaDB
            let decomposed = String(repeating: "e\u{301}", count: 26)
            var longName: TestingHTTPResponse?
            try await tester.test(.POST, "auth/register", beforeRequest: { req in
                json(&req, #"{"lastName":"\#(decomposed)","firstName":"B","email":"a@example.com","password":"ZakFit2026","passwordConfirmation":"ZakFit2026","adultDeclared":true}"#)
            }, afterResponse: { longName = $0 })
            #expect(longName?.status == .badRequest)
            let badEmail = try await register(#""email":"pas-un-email","# + ok)
            #expect(badEmail.status == .badRequest)
            let badZone = try await register(#""email":"a@example.com","timeZone":"Mars/Olympus","# + ok)
            #expect(badZone.status == .badRequest)
            var minor: TestingHTTPResponse?
            try await tester.test(.POST, "auth/register", beforeRequest: { req in
                json(&req, #"{"lastName":"A","firstName":"B","email":"a@example.com","password":"ZakFit2026","passwordConfirmation":"ZakFit2026","adultDeclared":false}"#)
            }, afterResponse: { minor = $0 })
            #expect(minor?.status == .badRequest)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM `user`") == 1)
        }
    }

    // MARK: - Connexion

    @Test("Connexion : jeton de 7 jours avec seulement sub, exp et iat, fuseau mis à jour, connexion journalisée")
    func loginSucceeds() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "zak@example.com")
            try await app.testing(method: .running(port: 0)).test(.POST, "auth/login", beforeRequest: { req in
                json(&req, #"{"email":" ZAK@example.com","password":"ZakFit2026","timeZone":"America/Montreal"}"#)
            }, afterResponse: { res in
                #expect(res.status == .ok)
                let body = try res.content.decode(LoginResponseDTO.self)
                #expect(body.expiresAt == Self.now.addingTimeInterval(7 * 24 * 3600))
                #expect(body.user.timeZone == "America/Montreal")
                // Le contenu du jeton : sub, exp et la date d'émission (RG08), ni rôle ni email (RG05)
                let claims = try self.claims(of: body.token)
                #expect(Set(claims.keys) == ["sub", "exp", "iat"])
                #expect(claims["sub"] as? String == user.id?.uuidString)
                #expect((claims["iat"] as? NSNumber)?.doubleValue == Self.now.timeIntervalSince1970)
            })
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM login_event WHERE id_user = \(bind: user.requireID())") == 1)
            #expect(try await User.find(user.id, on: app.db)?.timeZone == "America/Montreal")
        }
    }

    @Test("Connexion refusée : même message que l'email existe ou non ; 403 seulement après le bon mot de passe")
    func loginRejections() async throws {
        try await withAuthApp { app in
            try await makeUser(app, email: "actif@example.com")
            try await makeUser(app, email: "bloque@example.com", status: .blocked, blockedUntil: Self.now.addingTimeInterval(13 * 24 * 3600))
            try await makeUser(app, email: "suspendu@example.com", status: .suspended)
            let tester = try app.testing(method: .running(port: 0))
            func login(_ email: String, _ password: String) async throws -> TestingHTTPResponse {
                var result: TestingHTTPResponse?
                try await tester.test(.POST, "auth/login", beforeRequest: { req in
                    json(&req, #"{"email":"\#(email)","password":"\#(password)"}"#)
                }, afterResponse: { result = $0 })
                return try #require(result)
            }
            let wrong = try await login("actif@example.com", "Mauvais2026")
            let unknown = try await login("inconnu@example.com", "Mauvais2026")
            #expect(wrong.status == .unauthorized && unknown.status == .unauthorized)
            #expect(reason(wrong) == "Email ou mot de passe incorrect.")
            #expect(reason(wrong) == reason(unknown))
            // Compte bloqué, mauvais mot de passe : 401, pour ne rien révéler (RG04)
            let blockedWrong = try await login("bloque@example.com", "Mauvais2026")
            #expect(blockedWrong.status == .unauthorized)
            #expect(hasNoAccessCode(blockedWrong) && hasNoAccessCode(wrong))
            let blocked = try await login("bloque@example.com", Self.password)
            #expect(blocked.status == .forbidden)
            #expect(reason(blocked) == "Ton compte est bloqué jusqu'au 15/12/2026.")
            // Code lisible par la machine et jour de fin au fuseau du profil (recherche fiabilité § 2.4)
            let blockedBody = try blocked.content.decode(ErrorBody.self)
            #expect(blockedBody.code == "account_blocked")
            #expect(blockedBody.blockedUntil == "2026-12-15")
            let suspended = try await login("suspendu@example.com", Self.password)
            #expect(suspended.status == .forbidden)
            #expect(reason(suspended) == "Ton compte est suspendu.")
            #expect(errorCode(suspended) == "account_suspended")
            let suspendedObject = try #require(try JSONSerialization.jsonObject(with: Data(suspended.body.readableBytesView)) as? [String: Any])
            #expect(suspendedObject["blockedUntil"] == nil)
            #expect(suspendedObject["error"] as? Bool == true)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM login_event") == 0)
        }
    }

    @Test("Connexion : un blocage dont la date est passée est levé")
    func loginLiftsExpiredBlock() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "leve@example.com", status: .blocked, blockedUntil: Self.now.addingTimeInterval(-60))
            try await app.testing(method: .running(port: 0)).test(.POST, "auth/login", beforeRequest: { req in
                json(&req, #"{"email":"leve@example.com","password":"ZakFit2026"}"#)
            }, afterResponse: { res in
                #expect(res.status == .ok)
            })
            let reloaded = try #require(try await User.find(user.id, on: app.db))
            #expect(reloaded.status == .active && reloaded.blockedUntil == nil)
        }
    }

    @Test("Gatekeeper : la 31e requête sur /auth dans la minute reçoit 429")
    func authIsRateLimited() async throws {
        try await withAuthApp { app in
            let tester = try app.testing(method: .running(port: 0))
            for attempt in 1...31 {
                try await tester.test(.POST, "auth/login", beforeRequest: { req in
                    json(&req, #"{"email":"inconnu@example.com","password":"Mauvais2026"}"#)
                }, afterResponse: { res in
                    #expect(res.status == (attempt <= 30 ? .unauthorized : .tooManyRequests), "essai \(attempt)")
                })
            }
        }
    }

    @Test("Compte de démo : le mot de passe haché en $2b$ par generer_demo.py est accepté")
    func demoAccountLogin() async throws {
        let demoPassword = try #require(Environment.nonEmpty("DEMO_PASSWORD"), "DEMO_PASSWORD manque dans backend/.env")
        try await withAuthApp { app in
            try await app.db.transaction { db in
                try await SQLScript.run(file: sqlDirectory(app) + "03-donnees-demo.sql", on: db)
            }
            let zak = try #require(try await User.query(on: app.db).filter(\.$email == "zak.leboss@example.com").first())
            #expect(try app.password.verify(demoPassword, created: zak.passwordHash))
        }
    }

    // MARK: - Middlewares

    @Test("Routes protégées : 401 sans jeton, jeton invalide, expiré, d'une autre clé ou d'un compte supprimé")
    func protectedRoutesNeedValidToken() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "jeton@example.com")
            let gone = try await makeUser(app, email: "parti@example.com")
            let goneToken = try token(app, for: gone)
            try await gone.delete(on: app.db)
            let otherKey = JWTSigner.hs256(key: String(repeating: "x", count: 64))
            let cases: [(String, String?, HTTPStatus)] = [
                ("sans jeton", nil, .unauthorized),
                ("jeton illisible", "abc.def.ghi", .unauthorized),
                ("expiré", try token(app, for: user, issuedAt: Self.now.addingTimeInterval(-7 * 24 * 3600 - 1)), .unauthorized),
                ("autre clé", try otherKey.sign(UserPayload(userID: user.requireID(), issuedAt: Self.now)), .unauthorized),
                ("compte supprimé", goneToken, .unauthorized),
                ("valide, presque expiré", try token(app, for: user, issuedAt: Self.now.addingTimeInterval(-7 * 24 * 3600 + 60)), .ok),
            ]
            for (label, value, expected) in cases {
                try await app.testing().test(.GET, "appios/profile", beforeRequest: { req in
                    if let value { req.headers.bearerAuthorization = .init(token: value) }
                }, afterResponse: { res in
                    #expect(res.status == expected, "\(label)")
                    if expected == .unauthorized { #expect(reason(res) == "Session expirée. Reconnecte-toi.") }
                })
            }
        }
    }

    @Test("Routes protégées : 403 pour un compte bloqué ou suspendu, blocage échu levé, rôle relu en base")
    func accountStatusAndAdmin() async throws {
        try await withAuthApp { app in
            app.backoffice().get("ping") { _ in "pong" }
            let blocked = try await makeUser(app, email: "b@example.com", status: .blocked)
            let suspended = try await makeUser(app, email: "s@example.com", status: .suspended)
            let expired = try await makeUser(app, email: "e@example.com", status: .blocked, blockedUntil: Self.now.addingTimeInterval(-1))
            let user = try await makeUser(app, email: "u@example.com")
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let checks: [(User, String, HTTPStatus, String?)] = [
                (blocked, "appios/profile", .forbidden, "account_blocked"),
                (suspended, "appios/profile", .forbidden, "account_suspended"),
                (expired, "appios/profile", .ok, nil),
                (user, "backoffice/ping", .forbidden, "admin_only"),
                (admin, "backoffice/ping", .ok, nil),
                (suspended, "backoffice/ping", .forbidden, "account_suspended"),
            ]
            for (account, path, expected, code) in checks {
                let value = try token(app, for: account)
                try await app.testing().test(.GET, path, beforeRequest: { req in
                    req.headers.bearerAuthorization = .init(token: value)
                }, afterResponse: { res in
                    #expect(res.status == expected, "\(account.email) \(path)")
                    if let code {
                        #expect(errorCode(res) == code, "\(account.email) \(path)")
                        // Blocage sans date de fin : pas de blockedUntil
                        #expect((try? res.content.decode(ErrorBody.self).blockedUntil) == nil)
                    }
                })
            }
            // Non-régression : un 401 et un 404 n'ont ni code ni blockedUntil
            try await app.testing().test(.GET, "appios/profile", afterResponse: { res in
                #expect(res.status == .unauthorized)
                #expect(hasNoAccessCode(res))
            })
            let userToken = try token(app, for: user)
            try await app.testing().test(.GET, "appios/route-inconnue", beforeRequest: { req in
                req.headers.bearerAuthorization = .init(token: userToken)
            }, afterResponse: { res in
                #expect(res.status == .notFound)
                #expect(hasNoAccessCode(res))
            })
            #expect(try await User.find(expired.id, on: app.db)?.status == .active)
            // Un rôle retiré prend effet tout de suite : le jeton émis avant reste celui d'un utilisateur
            let adminToken = try token(app, for: admin)
            admin.role = .user
            try await admin.save(on: app.db)
            try await app.testing().test(.GET, "backoffice/ping", beforeRequest: { req in
                req.headers.bearerAuthorization = .init(token: adminToken)
            }, afterResponse: { res in
                #expect(res.status == .forbidden)
                #expect(reason(res) == "Accès réservé aux administrateurs.")
                #expect(errorCode(res) == "admin_only")
            })
        }
    }

    // MARK: - Profil

    @Test("Profil : lu d'après le jeton, sans hash ; email unique ; mot de passe et fuseau")
    func profileRoutes() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "moi@example.com")
            try await makeUser(app, email: "autre@example.com")
            let t = try token(app, for: user)
            let tester = try app.testing(method: .running(port: 0))
            func call(_ method: HTTPMethod, _ path: String, _ body: String) async throws -> TestingHTTPResponse {
                var result: TestingHTTPResponse?
                try await tester.test(method, path, beforeRequest: { req in json(&req, body, token: t) }, afterResponse: { result = $0 })
                return try #require(result)
            }
            let shown = try await call(.GET, "appios/profile", "{}")
            #expect(try shown.content.decode(ProfileResponseDTO.self).email == "moi@example.com")
            #expect(!shown.body.string.contains("password"))

            #expect(try await call(.PATCH, "appios/profile", #"{"email":"AUTRE@example.com"}"#).status == .conflict)
            #expect(try await call(.PATCH, "appios/profile", "{}").status == .badRequest)
            #expect(try await call(.PATCH, "appios/profile", #"{"firstName":"   "}"#).status == .badRequest)
            let renamed = try await call(.PATCH, "appios/profile", #"{"firstName":"Zakaria","email":" Moi2@Example.com"}"#)
            #expect(renamed.status == .ok)
            let renamedBody = try renamed.content.decode(ProfileResponseDTO.self)
            #expect(renamedBody.firstName == "Zakaria" && renamedBody.email == "moi2@example.com")

            #expect(try await call(.PATCH, "appios/profile/time-zone", #"{"timeZone":"Nowhere/City"}"#).status == .badRequest)
            #expect(try await call(.PATCH, "appios/profile/time-zone", #"{"timeZone":"Asia/Tokyo"}"#).status == .ok)

            let wrong = try await call(.PATCH, "appios/profile/password", #"{"currentPassword":"Mauvais2026","newPassword":"Muscu2027","newPasswordConfirmation":"Muscu2027"}"#)
            #expect(wrong.status == .badRequest)
            #expect(try await call(.PATCH, "appios/profile/password", #"{"currentPassword":"ZakFit2026","newPassword":"court1","newPasswordConfirmation":"court1"}"#).status == .badRequest)
            #expect(try await call(.PATCH, "appios/profile/password", #"{"currentPassword":"ZakFit2026","newPassword":"Muscu2027","newPasswordConfirmation":"Muscu2027"}"#).status == .ok)
            let hash = try #require(try await User.find(user.id, on: app.db)?.passwordHash)
            #expect(try app.password.verify("Muscu2027", created: hash))
        }
    }

    // MARK: - Consentement et profil de santé

    @Test("Consentement : donné une seule fois, profil de santé créé, historique gardé, 409 sans consentement")
    func consentLifecycle() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "c@example.com")
            let t = try token(app, for: user)
            let tester = try app.testing()
            func call(_ method: HTTPMethod, _ path: String, _ body: String = "{}") async throws -> TestingHTTPResponse {
                var result: TestingHTTPResponse?
                try await tester.test(method, path, beforeRequest: { req in json(&req, body, token: t) }, afterResponse: { result = $0 })
                return try #require(result)
            }
            #expect(try await call(.GET, "appios/health-profile").status == .conflict)
            #expect(try await call(.PATCH, "appios/health-consents/withdraw").status == .conflict)
            #expect(try await call(.POST, "appios/health-consents", #"{"textVersion":"2026-11-v1","accepted":false}"#).status == .badRequest)
            let granted = try await call(.POST, "appios/health-consents", #"{"textVersion":"2026-11-v1","accepted":true}"#)
            #expect(granted.status == .created)
            #expect(granted.body.string.contains(#""withdrawnAt":null"#))
            #expect(try await call(.POST, "appios/health-consents", #"{"textVersion":"2026-11-v1","accepted":true}"#).status == .conflict)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM health_profile WHERE id_user = \(bind: user.requireID())") == 1)
            #expect(try await call(.GET, "appios/profile").content.decode(ProfileResponseDTO.self).healthConsentActive)

            let withdrawn = try await call(.PATCH, "appios/health-consents/withdraw")
            #expect(withdrawn.status == .ok)
            let body = try withdrawn.content.decode(WithdrawHealthConsentResponseDTO.self)
            #expect(body.erased.healthProfile && body.calorieGoalMode == nil && body.manualKcal == nil)
            #expect(withdrawn.body.string.contains(#""calorieGoalMode":null"#))
            #expect(try await call(.GET, "appios/health-profile").status == .conflict)
            // Second consentement, puis l'historique : du plus récent au plus ancien
            app.clock = FixedClock(instant: Self.now.addingTimeInterval(3600))
            #expect(try await call(.POST, "appios/health-consents", #"{"textVersion":"2026-12-v2","accepted":true}"#).status == .created)
            let list = try await call(.GET, "appios/health-consents").content.decode([HealthConsentResponseDTO].self)
            #expect(list.map(\.textVersion) == ["2026-12-v2", "2026-11-v1"])
            #expect(list[0].withdrawnAt == nil && list[1].withdrawnAt != nil)
        }
    }

    @Test("Profil de santé : contrôles RG12 à RG17 sur l'état final, null efface, allergènes remplacés")
    func healthProfileRules() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "h@example.com")
            let t = try token(app, for: user)
            let tester = try app.testing()
            func patch(_ body: String) async throws -> TestingHTTPResponse {
                var result: TestingHTTPResponse?
                try await tester.test(.PATCH, "appios/health-profile", beforeRequest: { req in json(&req, body, token: t) }, afterResponse: { result = $0 })
                return try #require(result)
            }
            try await tester.test(.POST, "appios/health-consents", beforeRequest: { req in
                json(&req, #"{"textVersion":"2026-11-v1","accepted":true}"#, token: t)
            }, afterResponse: { #expect($0.status == .created) })

            let sql = app.db as! any SQLDatabase
            let eggs = try #require(try await sql.raw("SELECT id_allergen FROM allergen WHERE code = 'oeufs'").first()?.decode(column: "id_allergen", as: UUID.self))
            let milk = try #require(try await sql.raw("SELECT id_allergen FROM allergen WHERE code = 'lait'").first()?.decode(column: "id_allergen", as: UUID.self))

            #expect(try await patch("{}").status == .badRequest)
            #expect(try await patch(#"{"birthYear":1899}"#).status == .badRequest)
            #expect(try await patch(#"{"birthYear":2009}"#).status == .badRequest)   // 17 ans en 2026
            #expect(try await patch(#"{"birthYear":2008}"#).status == .ok)            // 18 ans
            #expect(try await patch(#"{"heightCm":99}"#).status == .badRequest)
            #expect(try await patch(#"{"sex":"other"}"#).status == .badRequest)
            #expect(try await patch(#"{"isVegan":true}"#).status == .badRequest)
            #expect(try await patch(#"{"isVegetarian":true,"meatPreference":"halal"}"#).status == .badRequest)
            #expect(try await patch(#"{"allergenIDs":["\#(eggs)","\#(eggs)"]}"#).status == .badRequest)
            #expect(try await patch(#"{"allergenIDs":["\#(UUID())"]}"#).status == .notFound)

            let full = try await patch(#"{"birthYear":1990,"sex":"male","heightCm":180,"activityLevel":"very_active","goalOrientation":"maintain","meatPreference":"halal","allergenIDs":["\#(eggs)","\#(milk)"]}"#)
            #expect(full.status == .ok)
            let body = try full.content.decode(HealthProfileResponseDTO.self)
            #expect(body.activityLevel == .veryActive && body.meatPreference == .halal)
            #expect(Set(body.allergens.map(\.code)) == ["oeufs", "lait"])
            #expect(!body.isComplete)   // pas encore de pesée
            #expect(full.body.string.contains(#""currentWeightKg":null"#))

            // Passer végétarien efface la préférence de viande ; la liste d'allergènes est remplacée
            let veggie = try await patch(#"{"isVegetarian":true,"isVegan":true,"allergenIDs":["\#(milk)"]}"#)
            let veggieBody = try veggie.content.decode(HealthProfileResponseDTO.self)
            #expect(veggieBody.meatPreference == nil && veggieBody.isVegan)
            #expect(veggieBody.allergens.map(\.code) == ["lait"])
            // Une préférence de viande pour un végétarien reste refusée ; null efface une valeur
            #expect(try await patch(#"{"meatPreference":"kosher"}"#).status == .badRequest)
            let cleared = try await patch(#"{"heightCm":null,"allergenIDs":[]}"#).content.decode(HealthProfileResponseDTO.self)
            #expect(cleared.heightCm == nil && cleared.allergens.isEmpty && cleared.birthYear == 1990)
        }
    }

    @Test("Retrait du consentement sur Zak : le décompte correspond à ce qui disparaît, le reste est gardé")
    func withdrawOnDemoAccount() async throws {
        try await withAuthApp { app in
            try await app.db.transaction { db in
                try await SQLScript.run(file: sqlDirectory(app) + "03-donnees-demo.sql", on: db)
            }
            let zak = try #require(try await User.query(on: app.db).filter(\.$email == "zak.leboss@example.com").first())
            let id = try zak.requireID()
            func n(_ q: SQLQueryString) async throws -> Int { try await count(app, q) }
            let before = (
                weighIns: try await n("SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: id)"),
                imported: try await n("SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: id) AND source = 'health'"),
                manual: try await n("SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: id) AND source = 'manual'"),
                estimated: try await n("SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: id) AND kcal_status = 'estimated'"),
                energy: try await n("SELECT COUNT(*) AS n FROM daily_active_energy WHERE id_user = \(bind: id)"),
                computed: try await n("SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g ON g.id_calorie_goal = h.id_calorie_goal WHERE g.id_user = \(bind: id) AND h.mode = 'computed'"),
                meals: try await n("SELECT COUNT(*) AS n FROM meal WHERE id_user = \(bind: id)"),
                goalsActivity: try await n("SELECT COUNT(*) AS n FROM activity_goal WHERE id_user = \(bind: id)")
            )
            let sql = app.db as! any SQLDatabase
            let goalBefore = try #require(try await sql.raw("SELECT mode, manual_kcal FROM calorie_goal WHERE id_user = \(bind: id)").first())
            let modeBefore = try goalBefore.decode(column: "mode", as: String.self)
            let lastComputed = try await sql.raw("""
                SELECT h.kcal_target FROM calorie_target_history h JOIN calorie_goal g ON g.id_calorie_goal = h.id_calorie_goal
                WHERE g.id_user = \(bind: id) AND h.mode = 'computed' ORDER BY h.effective_from DESC LIMIT 1
                """).first()?.decode(column: "kcal_target", as: Int.self)
            let expectedKcal = modeBefore == "computed"
                ? min(max(try #require(lastComputed), 1200), 6000)
                : try goalBefore.decode(column: "manual_kcal", as: Int.self)
            #expect(before.weighIns > 0 && before.computed > 0)

            let t = try token(app, for: zak)
            var response: WithdrawHealthConsentResponseDTO?
            try await app.testing().test(.PATCH, "appios/health-consents/withdraw", beforeRequest: { req in
                req.headers.bearerAuthorization = .init(token: t)
            }, afterResponse: { res in
                #expect(res.status == .ok)
                response = try res.content.decode(WithdrawHealthConsentResponseDTO.self)
            })
            let r = try #require(response)
            #expect(r.erased.healthProfile)
            #expect(r.erased.weighIns == before.weighIns)
            #expect(r.erased.importedActivities == before.imported)
            #expect(r.erased.activeEnergyDays == before.energy)
            #expect(r.erased.estimatedKcalCleared == before.estimated)
            #expect(r.erased.computedTargetVersions == before.computed)
            #expect(r.calorieGoalMode == .manual)
            #expect(r.manualKcal == expectedKcal)
            #expect(r.consent.withdrawnAt == Self.now)

            #expect(try await n("SELECT COUNT(*) AS n FROM health_profile WHERE id_user = \(bind: id)") == 0)
            #expect(try await n("SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: id)") == 0)
            #expect(try await n("SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: id) AND source = 'health'") == 0)
            #expect(try await n("SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: id) AND kcal_status = 'estimated'") == 0)
            #expect(try await n("SELECT COUNT(*) AS n FROM daily_active_energy WHERE id_user = \(bind: id)") == 0)
            // Gardés : séances saisies, repas, objectifs d'activité, historique des consentements
            #expect(try await n("SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: id) AND source = 'manual'") == before.manual)
            #expect(try await n("SELECT COUNT(*) AS n FROM meal WHERE id_user = \(bind: id)") == before.meals)
            #expect(try await n("SELECT COUNT(*) AS n FROM activity_goal WHERE id_user = \(bind: id)") == before.goalsActivity)
            #expect(try await n("SELECT COUNT(*) AS n FROM health_consent WHERE id_user = \(bind: id)") >= 1)
            // Objectif en mode saisi, plus aucune version calculée, une version saisie datée du jour local
            #expect(try await n("SELECT COUNT(*) AS n FROM calorie_goal WHERE id_user = \(bind: id) AND mode = 'manual' AND manual_kcal = \(bind: r.manualKcal ?? 0)") == 1)
            #expect(try await n("SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g ON g.id_calorie_goal = h.id_calorie_goal WHERE g.id_user = \(bind: id) AND h.mode = 'computed'") == 0)
            if modeBefore == "computed" {
                #expect(try await n("SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g ON g.id_calorie_goal = h.id_calorie_goal WHERE g.id_user = \(bind: id) AND h.mode = 'manual' AND h.effective_from = '2026-12-02' AND h.kcal_target = \(bind: expectedKcal)") == 1)
            }
        }
    }

    // MARK: - Suppression de compte

    @Test("Suppression de compte : mot de passe exigé, administrateur refusé, plus aucune donnée du compte")
    func deleteAccount() async throws {
        try await withAuthApp { app in
            try await app.db.transaction { db in
                try await SQLScript.run(file: sqlDirectory(app) + "03-donnees-demo.sql", on: db)
            }
            let sql = app.db as! any SQLDatabase
            let zak = try #require(try await User.query(on: app.db).filter(\.$email == "zak.leboss@example.com").first())
            let admin = try #require(try await User.query(on: app.db).filter(\.$role == .admin).first())
            // Les comptes de démo ont le mot de passe de DEMO_PASSWORD : on le remplace pour le test
            for account in [zak, admin] {
                account.passwordHash = try app.password.hash(Self.password)
                try await account.save(on: app.db)
            }
            let id = try zak.requireID()
            // Un aliment personnalisé de Zak, avec une portion et un allergène, pour couvrir les cascades
            let food = UUID()
            try await sql.raw("""
                INSERT INTO food (id_food, name_fr, kcal_100g, protein_100g, carbs_100g, fat_100g, created_at, id_user)
                VALUES (\(bind: food), 'Galette maison', 200, 5, 30, 6, NOW(6), \(bind: id))
                """).run()
            try await sql.raw("INSERT INTO food_portion (id_food_portion, label_fr, grams, id_food) VALUES (\(bind: UUID()), 'une galette', 80, \(bind: food))").run()
            try await sql.raw("INSERT INTO food_allergen (id_food, id_allergen) SELECT \(bind: food), id_allergen FROM allergen WHERE code = 'gluten'").run()

            // Les lignes du compte dans chaque table qui le référence, directement ou par un parent
            let perTable: [(String, SQLQueryString)] = [
                ("user", "SELECT COUNT(*) AS n FROM `user` WHERE id_user = \(bind: id)"),
                ("health_profile", "SELECT COUNT(*) AS n FROM health_profile WHERE id_user = \(bind: id)"),
                ("health_profile_allergen", "SELECT COUNT(*) AS n FROM health_profile_allergen a JOIN health_profile p ON p.id_health_profile = a.id_health_profile WHERE p.id_user = \(bind: id)"),
                ("health_consent", "SELECT COUNT(*) AS n FROM health_consent WHERE id_user = \(bind: id)"),
                ("food", "SELECT COUNT(*) AS n FROM food WHERE id_user = \(bind: id)"),
                ("food_portion", "SELECT COUNT(*) AS n FROM food_portion fp JOIN food f ON f.id_food = fp.id_food WHERE f.id_user = \(bind: id)"),
                ("food_allergen", "SELECT COUNT(*) AS n FROM food_allergen fa JOIN food f ON f.id_food = fa.id_food WHERE f.id_user = \(bind: id)"),
                ("meal", "SELECT COUNT(*) AS n FROM meal WHERE id_user = \(bind: id)"),
                ("meal_item", "SELECT COUNT(*) AS n FROM meal_item mi JOIN meal m ON m.id_meal = mi.id_meal WHERE m.id_user = \(bind: id)"),
                ("favorite_meal", "SELECT COUNT(*) AS n FROM favorite_meal WHERE id_user = \(bind: id)"),
                ("favorite_item", "SELECT COUNT(*) AS n FROM favorite_item fi JOIN favorite_meal f ON f.id_favorite_meal = fi.id_favorite_meal WHERE f.id_user = \(bind: id)"),
                ("activity", "SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: id)"),
                ("daily_active_energy", "SELECT COUNT(*) AS n FROM daily_active_energy WHERE id_user = \(bind: id)"),
                ("weigh_in", "SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: id)"),
                ("calorie_goal", "SELECT COUNT(*) AS n FROM calorie_goal WHERE id_user = \(bind: id)"),
                ("calorie_target_history", "SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g ON g.id_calorie_goal = h.id_calorie_goal WHERE g.id_user = \(bind: id)"),
                ("activity_goal", "SELECT COUNT(*) AS n FROM activity_goal WHERE id_user = \(bind: id)"),
                ("reminder_setting", "SELECT COUNT(*) AS n FROM reminder_setting WHERE id_user = \(bind: id)"),
                ("login_event", "SELECT COUNT(*) AS n FROM login_event WHERE id_user = \(bind: id)"),
            ]
            // Le test ne prouve quelque chose que si Zak a des lignes partout avant la suppression
            for (table, query) in perTable {
                #expect(try await count(app, query) > 0, "\(table) avant")
            }
            let usersBefore = try await count(app, "SELECT COUNT(*) AS n FROM `user`")
            let otherMeals = try await count(app, "SELECT COUNT(*) AS n FROM meal WHERE id_user <> \(bind: id)")
            let adminActions = try await count(app, "SELECT COUNT(*) AS n FROM admin_action")

            let tester = try app.testing(method: .running(port: 0))
            func delete(_ user: User, _ password: String) async throws -> TestingHTTPResponse {
                let t = try token(app, for: user)
                var result: TestingHTTPResponse?
                try await tester.test(.DELETE, "appios/profile", beforeRequest: { req in
                    json(&req, #"{"password":"\#(password)"}"#, token: t)
                }, afterResponse: { result = $0 })
                return try #require(result)
            }
            #expect(try await delete(zak, "Mauvais2026").status == .badRequest)
            #expect(try await delete(admin, Self.password).status == .conflict)
            // RG48 : un ancien administrateur qui a un journal ne se supprime pas (409, pas 500)
            let former = try await makeUser(app, email: "ancien.admin@example.com")
            try await sql.raw("""
                INSERT INTO admin_action (id_admin_action, action, target_kind, target_id, performed_at, id_user)
                VALUES (\(bind: UUID()), 'block', 'user', \(bind: id), NOW(6), \(bind: former.requireID()))
                """).run()
            let formerResponse = try await delete(former, Self.password)
            #expect(formerResponse.status == .conflict)
            #expect(reason(formerResponse).contains("journalisées"))

            #expect(try await delete(zak, Self.password).status == .noContent)
            for (table, query) in perTable {
                #expect(try await count(app, query) == 0, "\(table) après")
            }
            // Les autres comptes ne sont pas touchés ; le journal d'administration est gardé
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM `user`") == usersBefore)   // Zak en moins, l'ancien admin en plus
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM meal") == otherMeals)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM admin_action") == adminActions + 1)
        }
    }

    @Test("Mot de passe vérifié sur une route protégée : 10 essais par heure et par compte, puis 429")
    func passwordRoutesAreRateLimited() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "cible@example.com")
            let other = try await makeUser(app, email: "voisin@example.com")
            let tester = try app.testing(method: .running(port: 0))
            func wrongPassword(_ account: User) async throws -> HTTPStatus {
                let t = try token(app, for: account)
                var status: HTTPStatus?
                try await tester.test(.PATCH, "appios/profile/password", beforeRequest: { req in
                    json(&req, #"{"currentPassword":"Mauvais2026","newPassword":"Muscu2027","newPasswordConfirmation":"Muscu2027"}"#, token: t)
                }, afterResponse: { status = $0.status })
                return try #require(status)
            }
            for attempt in 1...10 {
                #expect(try await wrongPassword(user) == .badRequest, "essai \(attempt)")
            }
            #expect(try await wrongPassword(user) == .tooManyRequests)
            // La suppression du compte partage le même compteur
            let t = try token(app, for: user)
            try await tester.test(.DELETE, "appios/profile", beforeRequest: { req in
                json(&req, #"{"password":"ZakFit2026"}"#, token: t)
            }, afterResponse: { #expect($0.status == .tooManyRequests) })
            // Un autre compte n'est pas freiné
            #expect(try await wrongPassword(other) == .badRequest)
        }
    }

    @Test("Deux retraits simultanés : un seul réussit, l'autre reçoit 409 et rien n'est compté deux fois")
    func concurrentWithdrawals() async throws {
        try await withAuthApp { app in
            try await app.db.transaction { db in
                try await SQLScript.run(file: sqlDirectory(app) + "03-donnees-demo.sql", on: db)
            }
            let zak = try #require(try await User.query(on: app.db).filter(\.$email == "zak.leboss@example.com").first())
            let id = try zak.requireID()
            let weighIns = try await count(app, "SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: id)")
            let t = try token(app, for: zak)
            // Mode simulé : en mode serveur, chaque appel démarrerait son propre serveur
            let tester = try app.testing()
            @Sendable func withdraw() async throws -> (HTTPStatus, Int?) {
                var result: (HTTPStatus, Int?) = (.internalServerError, nil)
                try await tester.test(.PATCH, "appios/health-consents/withdraw", beforeRequest: { req in
                    req.headers.bearerAuthorization = .init(token: t)
                }, afterResponse: { res in
                    result = (res.status, try? res.content.decode(WithdrawHealthConsentResponseDTO.self).erased.weighIns)
                })
                return result
            }
            async let first = withdraw()
            async let second = withdraw()
            let results = try await [first, second]
            #expect(results.map(\.0).sorted { $0.code < $1.code } == [.ok, .conflict], "\(results)")
            #expect(results.compactMap(\.1) == [weighIns])
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM health_consent WHERE id_user = \(bind: id) AND withdrawn_at IS NOT NULL") >= 1)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM health_consent WHERE id_user = \(bind: id) AND withdrawn_at = \(bind: Self.now)") == 1)
        }
    }

    @Test("Retrait : objectif sans version calculée, valeur ramenée dans la plage, objectif déjà saisi")
    func withdrawCalorieGoalCases() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            /// Compte avec consentement actif et objectif ; renvoie l'identifiant de l'objectif
            func account(_ email: String, mode: String, manualKcal: Int?, macros: (Int, Int, Int),
                         versions: [(String, Int, String)]) async throws -> (User, UUID) {
                let user = try await makeUser(app, email: email)
                let userID = try user.requireID()
                try await sql.raw("INSERT INTO health_consent (id_health_consent, text_version, granted_at, id_user) VALUES (\(bind: UUID()), 'v1', \(bind: Self.now.addingTimeInterval(-86400)), \(bind: userID))").run()
                let goal = UUID()
                try await sql.raw("""
                    INSERT INTO calorie_goal (id_calorie_goal, mode, manual_kcal, protein_g_target, carbs_g_target, fat_g_target, updated_at, id_user)
                    VALUES (\(bind: goal), \(bind: mode), \(bind: manualKcal), \(bind: macros.0), \(bind: macros.1), \(bind: macros.2), \(bind: Self.now), \(bind: userID))
                    """).run()
                for (day, kcal, versionMode) in versions {
                    try await sql.raw("""
                        INSERT INTO calorie_target_history (id_calorie_target_history, effective_from, kcal_target, protein_g_target, carbs_g_target, fat_g_target, mode, id_calorie_goal)
                        VALUES (\(bind: UUID()), \(bind: LocalDate(day)!), \(bind: kcal), \(bind: macros.0), \(bind: macros.1), \(bind: macros.2), \(bind: versionMode), \(bind: goal))
                        """).run()
                }
                return (user, goal)
            }
            func withdraw(_ user: User) async throws -> WithdrawHealthConsentResponseDTO {
                let t = try token(app, for: user)
                var body: WithdrawHealthConsentResponseDTO?
                try await app.testing().test(.PATCH, "appios/health-consents/withdraw", beforeRequest: { req in
                    req.headers.bearerAuthorization = .init(token: t)
                }, afterResponse: { body = try $0.content.decode(WithdrawHealthConsentResponseDTO.self) })
                return try #require(body)
            }
            // La plus récente des versions calculées, pas la plus ancienne
            let (recent, _) = try await account("recent@example.com", mode: "computed", manualKcal: nil, macros: (100, 250, 70),
                                                versions: [("2026-11-01", 2100, "computed"), ("2026-11-20", 2350, "computed")])
            #expect(try await withdraw(recent).manualKcal == 2350)
            // Sans version : 4 × 100 + 4 × 250 + 9 × 70 = 2 030 kcal
            let (noVersion, _) = try await account("sans@example.com", mode: "computed", manualKcal: nil, macros: (100, 250, 70), versions: [])
            let noVersionBody = try await withdraw(noVersion)
            #expect(noVersionBody.manualKcal == 2030 && noVersionBody.erased.computedTargetVersions == 0)
            // Sous le plancher : 4 × 20 + 4 × 50 + 9 × 10 = 370, ramené à 1 200
            let (low, _) = try await account("bas@example.com", mode: "computed", manualKcal: nil, macros: (20, 50, 10), versions: [])
            #expect(try await withdraw(low).manualKcal == 1200)
            // Déjà en mode saisi : valeur inchangée, versions calculées effacées quand même, pas de nouvelle version
            let (manual, goal) = try await account("saisi@example.com", mode: "manual", manualKcal: 2500, macros: (100, 250, 70),
                                                   versions: [("2026-11-01", 2100, "computed"), ("2026-11-10", 2500, "manual")])
            let manualBody = try await withdraw(manual)
            #expect(manualBody.calorieGoalMode == .manual && manualBody.manualKcal == 2500)
            #expect(manualBody.erased.computedTargetVersions == 1)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM calorie_target_history WHERE id_calorie_goal = \(bind: goal)") == 1)
        }
    }
}
