import Fluent
import Foundation
import NIOCore
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests des lots E et F, back-office (contrat memoire-claude/a-faire/contrat-objectifs-admin-2026-12-04.md).
// Ils font partie de la suite « Socle avec base de test ». L'horloge des tests vaut le mercredi 2/12/2026 à 10 h UTC.
extension ZakFitAPITests {
    /// Groupe CIQUAL 09 « matières grasses »
    static let fatsGroup = UUID(uuidString: "5353ffda-2ca8-538f-a2b5-3ba45c9ba4d5")!

    /// Compte de rôle `user` avec un prénom et un nom
    func makeNamedUser(_ app: Application, _ email: String, _ first: String, _ last: String) async throws -> User {
        let user = try await makeUser(app, email: email)
        user.firstName = first
        user.lastName = last
        try await user.save(on: app.db)
        return user
    }

    /// Objectif d'activité inséré en SQL, valable depuis `from` (la route le daterait d'aujourd'hui)
    func insertGoal(_ app: Application, _ user: User, _ metric: String, _ period: String, _ target: Int,
                    category: UUID? = nil, from: String = "2026-11-01", to: String? = nil) async throws {
        try await (app.db as! any SQLDatabase).raw("""
            INSERT INTO activity_goal (id_activity_goal, metric, period, target_value, valid_from, valid_to, created_at,
                                       id_user, id_activity_category)
            VALUES (\(bind: UUID()), \(bind: metric), \(bind: period), \(bind: target), \(bind: LocalDate(from)!),
                    \(bind: to.map { LocalDate($0)! }), \(bind: Self.now), \(bind: try user.requireID()), \(bind: category))
            """).run()
    }

    /// Corps JSON d'une réponse, pour comparer les clés exactes
    func jsonObject(_ res: TestingHTTPResponse) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(res.body.readableBytesView)) as? [String: Any])
    }

    func actionCount(_ app: Application, _ action: String, target: UUID? = nil) async throws -> Int {
        var query: SQLQueryString = "SELECT COUNT(*) AS n FROM admin_action WHERE action = \(bind: action)"
        if let target { query += " AND target_id = \(bind: target)" }
        return try await count(app, query)
    }

    func iso(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }

    // MARK: - Accès

    @Test("Back-office : sur les 17 routes, 401 sans jeton, 403 pour un compte user et pour un admin suspendu ou bloqué")
    func backofficeAccess() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "u@example.com")
            let suspended = try await makeUser(app, email: "s.admin@example.com", role: .admin, status: .suspended)
            let blocked = try await makeUser(app, email: "b.admin@example.com", role: .admin, status: .blocked)
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let id = UUID()
            let routes: [(HTTPMethod, String)] = [
                (.GET, "backoffice/users"), (.GET, "backoffice/users/\(id)"), (.DELETE, "backoffice/users/\(id)"),
                (.PATCH, "backoffice/users/\(id)/status"), (.GET, "backoffice/admin-actions"),
                (.GET, "backoffice/foods"), (.POST, "backoffice/foods"), (.GET, "backoffice/foods/\(id)"),
                (.PATCH, "backoffice/foods/\(id)"), (.DELETE, "backoffice/foods/\(id)"),
                (.POST, "backoffice/foods/\(id)/portions"), (.DELETE, "backoffice/foods/\(id)/portions/\(id)"),
                (.GET, "backoffice/activity-types"), (.POST, "backoffice/activity-types"),
                (.GET, "backoffice/activity-types/\(id)"), (.PATCH, "backoffice/activity-types/\(id)"),
                (.DELETE, "backoffice/activity-types/\(id)"),
            ]
            #expect(routes.count == 17)
            let refused: [(User, String, String)] = [
                (user, "Accès réservé aux administrateurs.", "admin_only"),
                (suspended, "Ton compte est suspendu.", "account_suspended"),
                (blocked, "Ton compte est bloqué.", "account_blocked"),
            ]
            let adminToken = try token(app, for: admin)
            for (method, path) in routes {
                try await app.testing().test(method, path, beforeRequest: { req in json(&req, "{}") }, afterResponse: { res in
                    #expect(res.status == .unauthorized, "\(method) \(path) sans jeton")
                })
                for (account, message, code) in refused {
                    let res = try await call(app, method, path, "{}", token: try token(app, for: account))
                    #expect(res.status == .forbidden && reason(res) == message, "\(method) \(path) \(account.email)")
                    #expect(errorCode(res) == code, "\(method) \(path) \(account.email)")
                }
                // L'administrateur actif passe les middlewares (ici 400 ou 404 : l'identifiant n'existe pas)
                let res = try await call(app, method, path, "{}", token: adminToken)
                #expect(![.unauthorized, .forbidden, .internalServerError].contains(res.status), "\(method) \(path) \(res.status)")
            }
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM admin_action") == 0)
        }
    }

    // MARK: - Comptes (lot E)

    @Test("Back-office, comptes : filtres, tris, recherche, objectif atteint (H14), fiche, aucune donnée de santé (RG45)")
    func backofficeUserList() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let t = try token(app, for: admin)
            let alice = try await makeNamedUser(app, "alice@example.com", "Alice", "Martin")
            let bruno = try await makeNamedUser(app, "bruno@example.com", "Bruno", "Durand")
            let chloe = try await makeNamedUser(app, "chloe@example.com", "Chloé", "Petit")
            let david = try await makeNamedUser(app, "david@example.com", "David", "Moreau")
            try await backdateAccount(app, alice, to: "2026-11-01T12:00:00Z")
            // 23 h 30 UTC le 20/11, déjà le 21/11 à Paris : les filtres d'inscription sont en jours UTC
            try await backdateAccount(app, bruno, to: "2026-11-20T23:30:00Z")

            // Dernière semaine ISO complète : du lundi 23/11 au dimanche 29/11
            try await insertGoal(app, alice, "sessions", "week", 2)
            try await insertActivity(app, user: alice, ActivityRef.run, at: "2026-11-24T07:00:00Z", minutes: 30)
            try await insertActivity(app, user: alice, ActivityRef.briskWalk, at: "2026-11-26T07:00:00Z", minutes: 45)
            try await insertActivity(app, user: alice, ActivityRef.run, at: "2026-11-27T07:00:00Z", minutes: 20, ignored: true)
            try await insertGoal(app, bruno, "sessions", "week", 3)
            // Un objectif clos avant la semaine ne compte pas, même s'il serait atteint
            try await insertGoal(app, bruno, "sessions", "week", 1, from: "2026-10-01", to: "2026-11-15")
            try await insertActivity(app, user: bruno, ActivityRef.run, at: "2026-11-25T07:00:00Z", minutes: 30)
            // Objectif du jour : chaque jour de la semaine doit être atteint ; le dimanche manque
            try await insertGoal(app, chloe, "minutes", "day", 30)
            for day in 23...28 {
                try await insertActivity(app, user: chloe, ActivityRef.briskWalk, at: "2026-11-\(day)T07:00:00Z", minutes: 30)
            }
            // Objectif par séance : la meilleure séance cardio du jour
            try await insertGoal(app, david, "kcal", "session", 300, category: ActivityRef.cardio)
            try await insertActivity(app, user: david, ActivityRef.run, at: "2026-11-25T07:00:00Z", minutes: 30, kcal: "350")
            try await insertActivity(app, user: david, ActivityRef.briskWalk, at: "2026-11-26T07:00:00Z", minutes: 30, kcal: "100")

            // Connexions (RG53) et objectif calorique d'Alice
            for days in [1.0, 29.0, 31.0] {
                try await sql.raw("""
                    INSERT INTO login_event (id_login_event, logged_in_at, id_user)
                    VALUES (\(bind: UUID()), \(bind: Self.now.addingTimeInterval(-days * 86400)), \(bind: try alice.requireID()))
                    """).run()
            }
            try await sql.raw("""
                INSERT INTO calorie_goal (id_calorie_goal, mode, manual_kcal, protein_g_target, carbs_g_target, fat_g_target, updated_at, id_user)
                VALUES (\(bind: UUID()), 'manual', 2000, 100, 250, 70, \(bind: Self.now), \(bind: try alice.requireID()))
                """).run()
            try await insertMeal(app, user: alice, "2026-12-01", kcal: "200")
            let aliceToken = try token(app, for: alice)
            #expect(try await call(app, .POST, "appios/foods", customFood("Galette maison", kcal: "200", protein: "5", carbs: "30", fat: "6"),
                                   token: aliceToken).status == .created)

            func list(_ query: String) async throws -> PageDTO<AdminUserSummaryDTO> {
                let res = try await call(app, .GET, "backoffice/users\(query)", token: t)
                #expect(res.status == .ok, "\(query) \(res.body.string)")
                return try res.content.decode(PageDTO<AdminUserSummaryDTO>.self)
            }
            func emails(_ query: String) async throws -> [String] { try await list(query).items.map(\.email) }

            // Tri par défaut : inscription la plus récente d'abord
            let all = try await list("")
            #expect(all.metadata.total == 5 && all.items.last?.email == "alice@example.com" && all.items.dropLast().last?.email == "bruno@example.com")
            let a = try #require(all.items.first { $0.email == "alice@example.com" })
            #expect(a.activitiesCount == 2 && a.loginsLast30Days == 2 && a.calorieGoalMode == .manual)
            #expect(a.lastLoginAt == Self.now.addingTimeInterval(-86400))
            #expect(a.activityGoals.map(\.targetValue) == [2] && a.activityGoals.first?.activityCategoryID == nil)
            let d = try #require(all.items.first { $0.email == "david@example.com" })
            #expect(d.activityGoals.first?.activityCategoryCode == "cardio" && d.calorieGoalMode == nil && d.lastLoginAt == nil)
            #expect(all.items.first { $0.email == "bruno@example.com" }?.activityGoals.count == 1)

            // RG45 : exactement les champs du contrat, rien de plus (ni poids, ni régimes, ni valeur de l'objectif)
            let raw = try await call(app, .GET, "backoffice/users?search=alice", token: t)
            let item = try #require((try jsonObject(raw)["items"] as? [[String: Any]])?.first)
            #expect(Set(item.keys) == ["id", "lastName", "firstName", "email", "role", "status", "blockedUntil", "createdAt",
                                       "activitiesCount", "calorieGoalMode", "activityGoals", "lastLoginAt", "loginsLast30Days"])
            #expect(!raw.body.string.contains("2000"))

            #expect(Set(try await emails("?goalReached=true")) == ["alice@example.com", "david@example.com"])
            #expect(Set(try await emails("?goalReached=false")) == ["admin@example.com", "bruno@example.com", "chloe@example.com"])
            #expect(Set(try await emails("?minActivities=2&maxActivities=2")) == ["alice@example.com", "david@example.com"])
            #expect(try await emails("?minActivities=3") == ["chloe@example.com"])
            #expect(try await emails("?sort=lastName&order=asc") == ["bruno@example.com", "alice@example.com", "david@example.com",
                                                                     "chloe@example.com", "admin@example.com"])
            #expect(try await emails("?sort=activitiesCount").first == "chloe@example.com")
            #expect(try await emails("?sort=lastLoginAt&order=desc").first == "alice@example.com")
            #expect(try await emails("?search=MART") == ["alice@example.com"])
            #expect(try await emails("?search=chloe") == ["chloe@example.com"])
            #expect(try await emails("?search=Alice%20Martin") == ["alice@example.com"])
            #expect(try await emails("?search=%25%25").isEmpty)
            #expect(try await emails("?role=admin") == ["admin@example.com"])
            #expect(try await emails("?registeredFrom=2026-11-20&registeredTo=2026-11-20") == ["bruno@example.com"])
            #expect(try await list("?registeredTo=2026-11-21").metadata.total == 2)
            let page = try await list("?per=2&page=3")
            #expect(page.items.count == 1 && page.metadata.total == 5 && page.metadata.per == 2)
            try await sql.raw("UPDATE `user` SET status = 'suspended' WHERE id_user = \(bind: try bruno.requireID())").run()
            #expect(try await emails("?status=suspended") == ["bruno@example.com"])

            for query in ["?status=gone", "?role=root", "?search=a", "?sort=password", "?order=up", "?minActivities=-1",
                          "?minActivities=3&maxActivities=2", "?registeredFrom=2026-11-21&registeredTo=2026-11-20",
                          "?goalReached=yes", "?registeredFrom=21-11-2026", "?per=101"] {
                #expect(try await call(app, .GET, "backoffice/users\(query)", token: t).status == .badRequest, "\(query)")
            }

            // Fiche : la ligne de la liste et des compteurs d'usage, toujours sans donnée de santé
            let detailRes = try await call(app, .GET, "backoffice/users/\(try alice.requireID())", token: t)
            #expect(detailRes.status == .ok)
            let detail = try detailRes.content.decode(AdminUserDetailDTO.self)
            #expect(detail.mealsCount == 1 && detail.favoriteMealsCount == 0 && detail.customFoodsCount == 1 && detail.activitiesCount == 2)
            #expect(Set(try jsonObject(detailRes).keys) == Set(item.keys).union(["mealsCount", "favoriteMealsCount", "customFoodsCount"]))
            #expect(try await call(app, .GET, "backoffice/users/\(UUID())", token: t).status == .notFound)
            #expect(try await call(app, .GET, "backoffice/users/abc", token: t).status == .badRequest)
        }
    }

    /// Adresses des comptes du filtre « objectif atteint »
    func reachedEmails(_ app: Application, token t: String) async throws -> Set<String> {
        let res = try await call(app, .GET, "backoffice/users?goalReached=true&per=100", token: t)
        #expect(res.status == .ok, "\(res.body.string)")
        return Set(try res.content.decode(PageDTO<AdminUserSummaryDTO>.self).items.map(\.email))
    }

    @Test("Objectif de la semaine modifié ou supprimé en cours de semaine : une seule évaluation, avec la ligne du dimanche (M2)")
    func weekGoalEvaluatedWithSundayLine() async throws {
        try await withAuthApp { app in
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let t = try token(app, for: admin)
            // Semaine close du lundi 23/11 au dimanche 29/11 : 150 minutes pour F et H, une séance pour G
            let f = try await makeUser(app, email: "f@example.com")
            let g = try await makeUser(app, email: "g@example.com")
            let h = try await makeUser(app, email: "h@example.com")
            // F : 100 min jusqu'au mardi, puis 300 min depuis le mercredi → jugé sur 300, non atteint
            try await insertGoal(app, f, "minutes", "week", 100, to: "2026-11-24")
            try await insertGoal(app, f, "minutes", "week", 300, from: "2026-11-25")
            // H : 300 min jusqu'au mardi, puis 100 min → jugé sur 100, atteint
            try await insertGoal(app, h, "minutes", "week", 300, to: "2026-11-24")
            try await insertGoal(app, h, "minutes", "week", 100, from: "2026-11-25")
            for user in [f, h] {
                try await insertActivity(app, user: user, ActivityRef.run, at: "2026-11-23T08:00:00Z", minutes: 90)
                try await insertActivity(app, user: user, ActivityRef.run, at: "2026-11-27T08:00:00Z", minutes: 60)
            }
            // G : objectif supprimé le jeudi (clos au mercredi) → jugé sur la ligne de son dernier jour, atteint
            try await insertGoal(app, g, "sessions", "week", 1, to: "2026-11-25")
            try await insertActivity(app, user: g, ActivityRef.run, at: "2026-11-24T08:00:00Z", minutes: 30)

            let week = try await stats(app, token: t, "?from=2026-11-23&to=2026-11-29")
            // Avant la correction : 5 périodes évaluées, dont 3 atteintes (F et H comptés deux fois)
            #expect(week.goals.usersWithActivityGoals == 3)
            #expect(week.goals.activityGoalPeriodsEvaluated == 3 && week.goals.activityGoalPeriodsReached == 2)
            // Le filtre suit la même règle : l'ancienne cible de F (100 min) ne le marque plus « atteint »
            #expect(try await reachedEmails(app, token: t) == ["g@example.com", "h@example.com"])
        }
    }

    @Test("Filtre « objectif atteint » : dernière semaine close dans le fuseau du compte, en jours locaux (M3)")
    func goalReachedUsesAccountWeek() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let t = try token(app, for: admin)
            let paris = try await makeUser(app, email: "paris@example.com")
            let parisLate = try await makeUser(app, email: "paris-retard@example.com")
            let utc = try await makeUser(app, email: "utc@example.com")
            utc.timeZone = "UTC"
            try await sql.raw("UPDATE `user` SET time_zone = 'UTC' WHERE id_user = \(bind: try utc.requireID())").run()
            for user in [paris, parisLate, utc] { try await insertGoal(app, user, "sessions", "week", 1) }
            // Semaine du 23/11 pour « paris », semaine du 16/11 pour les deux autres
            try await insertActivity(app, user: paris, ActivityRef.run, at: "2026-11-25T08:00:00Z", minutes: 30)
            try await insertActivity(app, user: parisLate, ActivityRef.run, at: "2026-11-18T08:00:00Z", minutes: 30)
            try await insertActivity(app, user: utc, ActivityRef.run, at: "2026-11-18T08:00:00Z", minutes: 30)

            // Dimanche 29/11 à 23 h 30 UTC : déjà lundi 30/11 à Paris. La semaine du 23/11 est close à Paris, pas en UTC.
            app.clock = FixedClock(instant: instant("2026-11-29T23:30:00Z"))
            // Avant la correction (semaine UTC pour tous) : parisRetard et utc
            #expect(try await reachedEmails(app, token: t) == ["paris@example.com", "utc@example.com"])
            // Les statistiques jugent la semaine du 23/11 close pour les comptes de Paris seulement
            let week = try await stats(app, token: t, "?from=2026-11-23&to=2026-11-29")
            #expect(week.goals.activityGoalPeriodsEvaluated == 2 && week.goals.activityGoalPeriodsReached == 1)
        }
    }

    @Test("Back-office, statut : soi-même et autre admin 409, statut identique 409, blockedUntil contrôlé, blocage échu levé, journal")
    func backofficeUserStatus() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let otherAdmin = try await makeUser(app, email: "autre.admin@example.com", role: .admin)
            let target = try await makeUser(app, email: "cible@example.com")
            let t = try token(app, for: admin)
            let targetID = try target.requireID()
            func patch(_ user: UUID, _ body: String) async throws -> TestingHTTPResponse {
                try await call(app, .PATCH, "backoffice/users/\(user)/status", body, token: t)
            }

            #expect(try await patch(try admin.requireID(), #"{"status":"suspended"}"#).status == .conflict)
            for status in ["blocked", "suspended"] {
                let res = try await patch(try otherAdmin.requireID(), #"{"status":"\#(status)"}"#)
                #expect(res.status == .conflict && reason(res).contains("administrateur"), "\(status)")
            }
            #expect(try await patch(targetID, #"{"status":"active"}"#).status == .conflict)
            #expect(try await patch(targetID, #"{"status":"blocked","blockedUntil":"\#(iso(Self.now.addingTimeInterval(-1)))"}"#).status == .badRequest)
            #expect(try await patch(targetID, #"{"status":"blocked","blockedUntil":"\#(iso(Self.now))"}"#).status == .badRequest)
            #expect(try await patch(targetID, #"{"status":"suspended","blockedUntil":"2026-12-15T00:00:00Z"}"#).status == .badRequest)
            #expect(try await patch(targetID, #"{"status":"gone"}"#).status == .badRequest)
            #expect(try await patch(UUID(), #"{"status":"suspended"}"#).status == .notFound)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM admin_action") == 0)

            // Blocage jusqu'au 15/12 : l'accès est coupé dès la requête suivante
            let blocked = try await patch(targetID, #"{"status":"blocked","blockedUntil":"2026-12-15T00:00:00Z"}"#)
            #expect(blocked.status == .ok)
            let summary = try blocked.content.decode(AdminUserSummaryDTO.self)
            #expect(summary.status == .blocked && summary.blockedUntil == instant("2026-12-15T00:00:00Z"))
            let targetToken = try token(app, for: target)
            let denied = try await call(app, .GET, "appios/profile", token: targetToken)
            #expect(denied.status == .forbidden && reason(denied) == "Ton compte est bloqué jusqu'au 15/12/2026.")
            let deniedBody = try denied.content.decode(ErrorBody.self)
            #expect(deniedBody.code == "account_blocked" && deniedBody.blockedUntil == "2026-12-15")
            // Déjà bloqué, même avec une autre date (H7)
            #expect(try await patch(targetID, #"{"status":"blocked","blockedUntil":"2026-12-20T00:00:00Z"}"#).status == .conflict)
            let suspended = try await patch(targetID, #"{"status":"suspended"}"#).content.decode(AdminUserSummaryDTO.self)
            #expect(suspended.status == .suspended && suspended.blockedUntil == nil)
            #expect(try await patch(targetID, #"{"status":"active"}"#).status == .ok)
            #expect(try await call(app, .GET, "appios/profile", token: targetToken).status == .ok)

            // Blocage échu : levé d'abord, puis comparé (H7)
            try await sql.raw("""
                UPDATE `user` SET status = 'blocked', blocked_until = \(bind: Self.now.addingTimeInterval(-3600)) WHERE id_user = \(bind: targetID)
                """).run()
            #expect(try await patch(targetID, #"{"status":"active"}"#).status == .conflict)
            let reblocked = try await patch(targetID, #"{"status":"blocked"}"#)
            #expect(reblocked.status == .ok)
            #expect(try reblocked.content.decode(AdminUserSummaryDTO.self).blockedUntil == nil)

            // Décision 3 : un administrateur suspendu peut être réactivé par un autre
            try await sql.raw("UPDATE `user` SET status = 'suspended' WHERE id_user = \(bind: try otherAdmin.requireID())").run()
            #expect(try await patch(try otherAdmin.requireID(), #"{"status":"active"}"#).status == .ok)

            // Une ligne par changement réussi, aucune pour les refus, dans le journal (RG48)
            #expect(try await actionCount(app, "block", target: targetID) == 2)
            #expect(try await actionCount(app, "suspend", target: targetID) == 1)
            #expect(try await actionCount(app, "reactivate", target: targetID) == 1)
            #expect(try await actionCount(app, "reactivate", target: try otherAdmin.requireID()) == 1)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM admin_action") == 5)
            #expect(try await count(app, """
                SELECT COUNT(*) AS n FROM admin_action WHERE id_user = \(bind: try admin.requireID()) AND target_kind = 'user'
                """) == 5)
        }
    }

    @Test("Back-office, statut : deux changements simultanés du même compte ne donnent jamais 500 (sonde de concurrence)")
    func concurrentStatusChanges() async throws {
        try await withAuthApp { app in
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let target = try await makeUser(app, email: "cible@example.com")
            let t = try token(app, for: admin)
            let path = "backoffice/users/\(try target.requireID())/status"
            // Mode simulé : en mode serveur, chaque appel démarrerait son propre serveur
            let tester = try app.testing()
            @Sendable func change(_ body: String) async throws -> HTTPStatus {
                var status = HTTPStatus.internalServerError
                try await tester.test(.PATCH, path, beforeRequest: { req in
                    req.headers.contentType = .json
                    req.body = ByteBuffer(string: body)
                    req.headers.bearerAuthorization = .init(token: t)
                }, afterResponse: { status = $0.status })
                return status
            }
            // Le même changement deux fois : l'un passe, l'autre trouve le statut déjà en place
            async let first = change(#"{"status":"suspended"}"#)
            async let second = change(#"{"status":"suspended"}"#)
            let same = try await [first, second]
            #expect(same.sorted { $0.code < $1.code } == [.ok, .conflict], "\(same)")
            #expect(try await actionCount(app, "suspend") == 1)
            // Deux changements différents : ils passent l'un après l'autre
            async let third = change(#"{"status":"active"}"#)
            async let fourth = change(#"{"status":"blocked"}"#)
            let different = try await [third, fourth]
            #expect(!different.contains(.internalServerError), "\(different)")
            #expect(different.contains(.ok), "\(different)")
        }
    }

    @Test("Back-office, suppression : même transaction que le journal, soi-même et admins refusés, plus aucune donnée du compte")
    func backofficeUserDeletion() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            // Une transaction Fluent imbriquée réutilise la connexion de la transaction ouverte (condition d'arrêt du contrat)
            try await app.db.transaction { db in
                let outer = try await (db as! any SQLDatabase).raw("SELECT CONNECTION_ID() AS id").first()?.decode(column: "id", as: Int.self)
                let inner = try await db.transaction { nested in
                    try await (nested as! any SQLDatabase).raw("SELECT CONNECTION_ID() AS id").first()?.decode(column: "id", as: Int.self)
                }
                #expect(outer != nil && outer == inner)
            }

            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let otherAdmin = try await makeUser(app, email: "autre.admin@example.com", role: .admin)
            let former = try await makeUser(app, email: "ancien.admin@example.com")
            let target = try await makeNamedUser(app, "cible.unique@example.com", "Prenomcible", "Nomcible")
            let t = try token(app, for: admin)
            let targetID = try target.requireID()
            try await sql.raw("""
                INSERT INTO admin_action (id_admin_action, action, target_kind, target_id, performed_at, id_user)
                VALUES (\(bind: UUID()), 'update', 'food', \(bind: Ref.chicken), \(bind: Self.now), \(bind: try former.requireID()))
                """).run()
            // Des données dans plusieurs tables
            let targetToken = try token(app, for: target)
            #expect(try await call(app, .POST, "appios/foods", customFood("Galette", kcal: "200", protein: "5", carbs: "30", fat: "6"),
                                   token: targetToken).status == .created)
            try await insertMeal(app, user: target, "2026-12-01", kcal: "300")
            try await insertActivity(app, user: target, ActivityRef.run, at: "2026-12-01T07:00:00Z", minutes: 30)

            let selfRes = try await call(app, .DELETE, "backoffice/users/\(try admin.requireID())", token: t)
            #expect(selfRes.status == .conflict && reason(selfRes) == "Un administrateur ne peut pas supprimer son propre compte.")
            #expect(try await call(app, .DELETE, "backoffice/users/\(try otherAdmin.requireID())", token: t).status == .conflict)
            // RG48 : un ancien administrateur qui a un journal ; la ligne delete_user est annulée avec la suppression
            let formerRes = try await call(app, .DELETE, "backoffice/users/\(try former.requireID())", token: t)
            #expect(formerRes.status == .conflict && reason(formerRes).contains("journalisées"))
            #expect(try await actionCount(app, "delete_user") == 0)
            #expect(try await User.find(former.id, on: app.db) != nil)
            #expect(try await call(app, .DELETE, "backoffice/users/\(UUID())", token: t).status == .notFound)

            #expect(try await call(app, .DELETE, "backoffice/users/\(targetID)", token: t).status == .noContent)
            #expect(try await User.find(targetID, on: app.db) == nil)
            for table in ["meal", "activity", "food", "login_event", "reminder_setting"] {
                #expect(try await count(app, "SELECT COUNT(*) AS n FROM \(unsafeRaw: table) WHERE id_user = \(bind: targetID)") == 0, "\(table)")
            }
            #expect(try await count(app, """
                SELECT COUNT(*) AS n FROM admin_action
                WHERE action = 'delete_user' AND target_kind = 'user' AND target_id = \(bind: targetID) AND id_user = \(bind: try admin.requireID())
                """) == 1)
            // Le journal ne contient ni nom ni email de la cible
            let journal = try await call(app, .GET, "backoffice/admin-actions", token: t)
            #expect(journal.status == .ok && journal.body.string.contains(targetID.uuidString))
            for text in ["cible.unique", "Nomcible", "Prenomcible"] { #expect(!journal.body.string.contains(text)) }
            #expect(try await call(app, .DELETE, "backoffice/users/\(targetID)", token: t).status == .notFound)
            // Le jeton de la cible ne sert plus
            #expect(try await call(app, .GET, "appios/profile", token: targetToken).status == .unauthorized)
        }
    }

    @Test("Back-office, journal : du plus récent au plus ancien, filtres, pagination, nom de l'administrateur seulement")
    func backofficeAdminActions() async throws {
        try await withAuthApp { app in
            let admin = try await makeNamedUser(app, "admin@example.com", "Sofia", "Admin")
            admin.role = .admin
            try await admin.save(on: app.db)
            let otherAdmin = try await makeUser(app, email: "autre.admin@example.com", role: .admin)
            let target = try await makeUser(app, email: "cible@example.com")
            let t = try token(app, for: admin)
            let path = "backoffice/users/\(try target.requireID())/status"
            #expect(try await call(app, .PATCH, path, #"{"status":"blocked"}"#, token: t).status == .ok)
            app.clock = FixedClock(instant: Self.now.addingTimeInterval(60))
            #expect(try await call(app, .PATCH, path, #"{"status":"active"}"#, token: try token(app, for: otherAdmin)).status == .ok)
            app.clock = FixedClock(instant: Self.now.addingTimeInterval(86400))
            let food = try await call(app, .POST, "backoffice/foods", #"""
                {"nameFr":"Huile test","nameEn":"Test oil","kcal100g":900,"protein100g":0,"carbs100g":0,"fat100g":100,"foodGroupID":"\#(Self.fatsGroup)"}
                """#, token: t)
            #expect(food.status == .created)

            func list(_ query: String) async throws -> PageDTO<AdminActionResponseDTO> {
                let res = try await call(app, .GET, "backoffice/admin-actions\(query)", token: t)
                #expect(res.status == .ok, "\(query) \(res.body.string)")
                return try res.content.decode(PageDTO<AdminActionResponseDTO>.self)
            }
            let all = try await list("")
            #expect(all.metadata.total == 3 && all.items.map(\.action) == [.create, .reactivate, .block])
            #expect(all.items.first?.targetKind == .food && all.items.first?.adminFirstName == "Sofia" && all.items.first?.adminLastName == "Admin")
            #expect(all.items[1].adminID == otherAdmin.id && all.items[2].targetID == target.id)
            #expect(try await list("?action=block").items.map(\.action) == [.block])
            #expect(try await list("?targetKind=user").metadata.total == 2)
            #expect(try await list("?targetKind=activity_type").metadata.total == 0)
            #expect(try await list("?adminID=\(try otherAdmin.requireID())").items.map(\.action) == [.reactivate])
            #expect(try await list("?from=2026-12-03").items.map(\.action) == [.create])
            #expect(try await list("?to=2026-12-02").metadata.total == 2)
            #expect(try await list("?from=2026-12-02&to=2026-12-02").metadata.total == 2)
            let page = try await list("?per=1&page=2")
            #expect(page.items.map(\.action) == [.reactivate] && page.metadata.total == 3)
            for query in ["?action=destroy", "?targetKind=meal", "?adminID=abc", "?from=2026-12-03&to=2026-12-02", "?page=0"] {
                #expect(try await call(app, .GET, "backoffice/admin-actions\(query)", token: t).status == .badRequest, "\(query)")
            }
        }
    }

    // MARK: - Aliments de base (lot F)

    @Test("Back-office, aliments : base seulement, huile d'olive acceptée (100,15 g), utilisé archivé, jamais utilisé supprimé, journal")
    func backofficeBaseFoods() async throws {
        try await withAuthApp { app in
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let user = try await makeUser(app, email: "u@example.com")
            let t = try token(app, for: admin)
            let userToken = try token(app, for: user)
            let custom = try await call(app, .POST, "appios/foods", customFood("Zzgalette perso", kcal: "200", protein: "5", carbs: "30", fat: "6"),
                                        token: userToken).content.decode(FoodDetailResponseDTO.self)
            let baseActive = try await count(app, "SELECT COUNT(*) AS n FROM food WHERE id_user IS NULL AND is_archived = FALSE")

            func list(_ query: String) async throws -> PageDTO<AdminFoodSummaryDTO> {
                let res = try await call(app, .GET, "backoffice/foods\(query)", token: t)
                #expect(res.status == .ok, "\(query) \(res.body.string)")
                return try res.content.decode(PageDTO<AdminFoodSummaryDTO>.self)
            }
            // Liste : aliments de base seulement (RG19), avec leur nombre d'usages
            try await insertMeal(app, user: user, "2026-12-01", kcal: "204")
            #expect(try await list("").metadata.total == baseActive)
            #expect(try await list("?search=zzgalette").metadata.total == 0)
            let chickenRow = try #require(try await list("?search=poulet&per=100").items.first { $0.id == Ref.chicken })
            #expect(chickenRow.usageCount == 1 && chickenRow.ciqualCode != nil)
            #expect(try await list("?foodGroupID=\(Self.fatsGroup)&per=100").items.allSatisfy { $0.foodGroupID == Self.fatsGroup })
            let english = try await list("?lang=en&per=3").items.map(\.nameEn)
            #expect(english == english.sorted { $0.localizedCaseInsensitiveCompare($1) != .orderedDescending })
            for query in ["?search=a", "?archived=maybe", "?lang=de", "?foodGroupID=abc"] {
                #expect(try await call(app, .GET, "backoffice/foods\(query)", token: t).status == .badRequest, "\(query)")
            }

            // Un aliment personnel n'existe pas pour le back-office (RG19)
            for (method, path, body) in [(HTTPMethod.GET, "backoffice/foods/\(custom.id)", "{}"),
                                         (.PATCH, "backoffice/foods/\(custom.id)", #"{"labelsVerified":true}"#),
                                         (.DELETE, "backoffice/foods/\(custom.id)", "{}"),
                                         (.POST, "backoffice/foods/\(custom.id)/portions", #"{"labelFr":"1 part","labelEn":"1 serving","grams":50}"#)] {
                #expect(try await call(app, method, path, body, token: t).status == .notFound, "\(method) \(path)")
            }
            let chickenRes = try await call(app, .GET, "backoffice/foods/\(Ref.chicken)", token: t)
            #expect(chickenRes.status == .ok)
            #expect(try jsonObject(chickenRes)["compatibility"] is NSNull)

            // Huile d'olive de CIQUAL : 100,15 g de macros, acceptée en aliment de base (C10), refusée en aliment perso
            let oliveOil = #"{"nameFr":"Huile d'olive test","nameEn":"Test olive oil","kcal100g":899,"protein100g":0.25,"carbs100g":0,"fat100g":99.9"#
            let refused = try await call(app, .POST, "appios/foods", oliveOil + "}", token: userToken)
            #expect(refused.status == .badRequest && reason(refused).contains("100 g"))
            let created = try await call(app, .POST, "backoffice/foods", oliveOil + #","foodGroupID":"\#(Self.fatsGroup)","portions":[{"labelFr":"1 cuillère à soupe","labelEn":"1 tablespoon","grams":10,"provenance":"estimation ZakFit"}]}"#, token: t)
            #expect(created.status == .created, "\(created.body.string)")
            let oil = try created.content.decode(BaseFoodDetailResponseDTO.self)
            #expect(!oil.isCustom && oil.ciqualCode == nil && oil.compatibility == nil && oil.protein100g + oil.fat100g == dec("100.15"))
            #expect(oil.portions.map(\.provenance) == ["estimation ZakFit"] && oil.portions.map(\.labelEn) == ["1 tablespoon"])
            #expect(try jsonObject(created)["compatibility"] is NSNull)
            #expect(try await actionCount(app, "create", target: oil.id) == 1)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM food WHERE id_food = \(bind: oil.id) AND id_user IS NULL") == 1)

            // Contrôles propres à l'aliment de base : nom anglais, groupe, somme jusqu'à 100,5 g, libellé anglais des unités
            let base = #"{"nameFr":"Essai","kcal100g":100,"protein100g":10,"carbs100g":10,"fat100g":2"#
            for (body, expected) in [
                (base + #","foodGroupID":"\#(Self.fatsGroup)"}"#, HTTPStatus.badRequest),
                (base + #","nameEn":"  ","foodGroupID":"\#(Self.fatsGroup)"}"#, .badRequest),
                (base + #","nameEn":"Test"}"#, .badRequest),
                (base + #","nameEn":"Test","foodGroupID":"\#(UUID())"}"#, .notFound),
                (#"{"nameFr":"Trop","nameEn":"Too much","kcal100g":900,"protein100g":0.6,"carbs100g":0,"fat100g":99.95,"foodGroupID":"\#(Self.fatsGroup)"}"#, .badRequest),
                (base + #","nameEn":"Test","foodGroupID":"\#(Self.fatsGroup)","portions":[{"labelFr":"1 part","grams":50}]}"#, .badRequest),
                (base + #","nameEn":"Test","foodGroupID":"\#(Self.fatsGroup)","portions":[{"labelFr":"1 part","labelEn":"1 serving","grams":50,"provenance":"\#(String(repeating: "x", count: 201))"}]}"#, .badRequest),
            ] {
                let res = try await call(app, .POST, "backoffice/foods", body, token: t)
                #expect(res.status == expected, "\(body) \(res.body.string)")
            }
            #expect(try await actionCount(app, "create") == 1)

            // Modification sur l'état final, archivage et désarchivage (H19), journalisés
            let patched = try await call(app, .PATCH, "backoffice/foods/\(Ref.chicken)", #"{"labelsVerified":true,"containsAlcohol":false}"#, token: t)
            #expect(patched.status == .ok)
            #expect(try patched.content.decode(BaseFoodDetailResponseDTO.self).labelsVerified)
            for body in [#"{"nameEn":null}"#, #"{"foodGroupID":null}"#, #"{"isArchived":null}"#, "{}", #"{"fat100g":95}"#] {
                #expect(try await call(app, .PATCH, "backoffice/foods/\(Ref.chicken)", body, token: t).status == .badRequest, "\(body)")
            }
            #expect(try await call(app, .PATCH, "backoffice/foods/\(oil.id)", #"{"isArchived":true}"#, token: t).status == .ok)
            #expect(try await actionCount(app, "archive", target: oil.id) == 1)
            // Un aliment archivé ne prend pas de nouvelle unité (H19), mais se modifie et se désarchive
            #expect(try await call(app, .POST, "backoffice/foods/\(oil.id)/portions", #"{"labelFr":"1 c. à café","labelEn":"1 teaspoon","grams":5}"#, token: t).status == .conflict)
            #expect(try await list("?archived=true").items.map(\.id) == [oil.id])
            let unarchived = try await call(app, .PATCH, "backoffice/foods/\(oil.id)", #"{"isArchived":false,"labelsVerified":true}"#, token: t)
            #expect(unarchived.status == .ok)
            #expect(try !unarchived.content.decode(BaseFoodDetailResponseDTO.self).isArchived)
            #expect(try await actionCount(app, "update", target: oil.id) == 1)
            #expect(try await actionCount(app, "update", target: Ref.chicken) == 1)

            // Unités : libellé anglais obligatoire, provenance gardée ; unité utilisée 409 ; suppression journalisée `update` (C15)
            #expect(try await call(app, .POST, "backoffice/foods/\(oil.id)/portions", #"{"labelFr":"1 c. à café","grams":5}"#, token: t).status == .badRequest)
            let portionRes = try await call(app, .POST, "backoffice/foods/\(oil.id)/portions", #"{"labelFr":"1 c. à café","labelEn":"1 teaspoon","grams":5,"provenance":"Ciqual"}"#, token: t)
            #expect(portionRes.status == .created)
            let portion = try portionRes.content.decode(FoodPortionResponseDTO.self)
            #expect(portion.provenance == "Ciqual" && portion.labelEn == "1 teaspoon")
            #expect(try await call(app, .DELETE, "backoffice/foods/\(oil.id)/portions/\(portion.id)", token: t).status == .noContent)
            #expect(try await call(app, .DELETE, "backoffice/foods/\(oil.id)/portions/\(portion.id)", token: t).status == .notFound)
            #expect(try await call(app, .DELETE, "backoffice/foods/\(Ref.chicken)/portions/\(Ref.eggPortion)", token: t).status == .notFound)
            #expect(try await call(app, .POST, "appios/meals", #"{"mealType":"lunch","eatenOn":"2026-12-02","origin":"manual","items":[{"foodID":"\#(Ref.egg)","foodPortionID":"\#(Ref.eggPortion)","portionCount":2}]}"#,
                                   token: userToken).status == .created)
            #expect(try await call(app, .DELETE, "backoffice/foods/\(Ref.egg)/portions/\(Ref.eggPortion)", token: t).status == .conflict)
            #expect(try await actionCount(app, "update", target: oil.id) == 3)
            #expect(try await actionCount(app, "update", target: Ref.egg) == 0)

            // RG46 : utilisé, archivé ; jamais utilisé, supprimé avec ses unités
            let archived = try await call(app, .DELETE, "backoffice/foods/\(Ref.chicken)", token: t).content.decode(DeletionOutcomeDTO.self)
            #expect(archived.outcome == .archived)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM food WHERE id_food = \(bind: Ref.chicken) AND is_archived = TRUE") == 1)
            #expect(try await call(app, .GET, "appios/foods/\(Ref.chicken)", token: userToken).status == .ok)
            let deleted = try await call(app, .DELETE, "backoffice/foods/\(oil.id)", token: t).content.decode(DeletionOutcomeDTO.self)
            #expect(deleted.outcome == .deleted)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM food WHERE id_food = \(bind: oil.id)") == 0)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM food_portion WHERE id_food = \(bind: oil.id)") == 0)
            #expect(try await actionCount(app, "archive", target: Ref.chicken) == 1)
            #expect(try await actionCount(app, "delete", target: oil.id) == 1)
            #expect(try await call(app, .DELETE, "backoffice/foods/\(oil.id)", token: t).status == .notFound)
            // L'app ne modifie toujours pas un aliment de base
            #expect(try await call(app, .PATCH, "appios/foods/\(Ref.rice)", #"{"labelsVerified":true}"#, token: userToken).status == .forbidden)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM admin_action WHERE id_user <> \(bind: try admin.requireID())") == 0)
        }
    }

    // MARK: - Types d'activité (lot F)

    @Test("Back-office, types d'activité : code unique, MET jamais modifié, difficulté tirée du MET, utilisé archivé, journal")
    func backofficeActivityTypes() async throws {
        try await withAuthApp { app in
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let user = try await makeUser(app, email: "u@example.com")
            let t = try token(app, for: admin)
            let activeTypes = try await count(app, "SELECT COUNT(*) AS n FROM activity_type WHERE is_archived = FALSE")
            func list(_ query: String) async throws -> PageDTO<ActivityTypeResponseDTO> {
                let res = try await call(app, .GET, "backoffice/activity-types\(query)", token: t)
                #expect(res.status == .ok, "\(query) \(res.body.string)")
                return try res.content.decode(PageDTO<ActivityTypeResponseDTO>.self)
            }
            #expect(try await list("").metadata.total == activeTypes)
            #expect(try await list("?activityCategoryID=\(ActivityRef.cardio)&per=100").items.allSatisfy { $0.activityCategory.code == "cardio" })
            for query in ["?search=a", "?archived=no", "?lang=it", "?activityCategoryID=x"] {
                #expect(try await call(app, .GET, "backoffice/activity-types\(query)", token: t).status == .badRequest, "\(query)")
            }

            let climbing = #""compendiumCode":"15535","nameFr":"Escalade en salle","nameEn":"Indoor rock climbing","activityCategoryID":"\#(ActivityRef.cardio)""#
            let res = try await call(app, .POST, "backoffice/activity-types",
                                     "{" + climbing + #","met":5.8,"difficulty":null,"instructionsFr":"Échauffe-toi.","muscleGroupIDs":["\#(ActivityRef.legs)","\#(ActivityRef.glutes)"]}"#, token: t)
            #expect(res.status == .created, "\(res.body.string)")
            let created = try res.content.decode(ActivityTypeResponseDTO.self)
            #expect(created.difficulty == .moderate && created.met == dec("5.8") && created.compendiumCode == "15535")
            #expect(Set(created.muscleGroups.map(\.id)) == [ActivityRef.legs, ActivityRef.glutes] && created.instructionsEn == nil)
            #expect(try await actionCount(app, "create", target: created.id) == 1)
            #expect(try await list("?search=escal").items.map(\.id) == [created.id])

            for (body, expected) in [
                ("{" + climbing + #","met":5.8}"#, HTTPStatus.conflict),
                (#"{"compendiumCode":"1553","nameFr":"A","nameEn":"A","met":3,"activityCategoryID":"\#(ActivityRef.cardio)"}"#, .badRequest),
                (#"{"compendiumCode":"1553a","nameFr":"A","nameEn":"A","met":3,"activityCategoryID":"\#(ActivityRef.cardio)"}"#, .badRequest),
                (#"{"compendiumCode":"99001","nameFr":"A","nameEn":"A","met":0.9,"activityCategoryID":"\#(ActivityRef.cardio)"}"#, .badRequest),
                (#"{"compendiumCode":"99001","nameFr":"A","nameEn":"A","met":5.85,"activityCategoryID":"\#(ActivityRef.cardio)"}"#, .badRequest),
                (#"{"compendiumCode":"99001","nameFr":" ","nameEn":"A","met":3,"activityCategoryID":"\#(ActivityRef.cardio)"}"#, .badRequest),
                (#"{"compendiumCode":"99001","nameFr":"A","nameEn":"A","met":3,"activityCategoryID":"\#(UUID())"}"#, .notFound),
                (#"{"compendiumCode":"99001","nameFr":"A","nameEn":"A","met":3,"activityCategoryID":"\#(ActivityRef.cardio)","muscleGroupIDs":["\#(UUID())"]}"#, .notFound),
                (#"{"compendiumCode":"99001","nameFr":"A","nameEn":"A","met":3,"activityCategoryID":"\#(ActivityRef.cardio)","muscleGroupIDs":["\#(ActivityRef.legs)","\#(ActivityRef.legs)"]}"#, .badRequest),
                (#"{"compendiumCode":"99001","nameFr":"A","nameEn":"A","met":3,"activityCategoryID":"\#(ActivityRef.cardio)","instructionsEn":"\#(String(repeating: "x", count: 2001))"}"#, .badRequest),
            ] {
                let r = try await call(app, .POST, "backoffice/activity-types", body, token: t)
                #expect(r.status == expected, "\(body.prefix(120)) \(r.body.string)")
            }
            // Difficulté envoyée : gardée telle quelle ; tirée du MET sinon (sous 3 : facile ; 6 et plus : difficile)
            let easy = try await call(app, .POST, "backoffice/activity-types",
                                      #"{"compendiumCode":"99002","nameFr":"Étirements","nameEn":"Stretching","met":2.3,"activityCategoryID":"\#(ActivityRef.yogaCategory)"}"#, token: t)
                .content.decode(ActivityTypeResponseDTO.self)
            #expect(easy.difficulty == .easy && easy.muscleGroups.isEmpty)
            let forced = try await call(app, .POST, "backoffice/activity-types",
                                        #"{"compendiumCode":"99003","nameFr":"Sprint","nameEn":"Sprint","met":6,"difficulty":"moderate","activityCategoryID":"\#(ActivityRef.cardio)"}"#, token: t)
                .content.decode(ActivityTypeResponseDTO.self)
            #expect(forced.difficulty == .moderate)
            #expect(AdminActivityTypeService.difficulty(met: 6) == .hard && AdminActivityTypeService.difficulty(met: dec("5.9")) == .moderate
                    && AdminActivityTypeService.difficulty(met: 3) == .moderate && AdminActivityTypeService.difficulty(met: dec("2.9")) == .easy)

            // PATCH : ni MET ni code (400, même à null), corps vide 400, champs obligatoires non nuls
            let path = "backoffice/activity-types/\(created.id)"
            for body in [#"{"met":6}"#, #"{"met":null}"#, #"{"compendiumCode":"15535"}"#, #"{"nameFr":"X","met":5.8}"#, "{}",
                         #"{"nameFr":null}"#, #"{"difficulty":null}"#, #"{"activityCategoryID":null}"#, #"{"isArchived":null}"#,
                         #"{"muscleGroupIDs":null}"#, #"{"difficulty":"extreme"}"#] {
                #expect(try await call(app, .PATCH, path, body, token: t).status == .badRequest, "\(body)")
            }
            let metRes = try await call(app, .PATCH, path, #"{"met":6}"#, token: t)
            #expect(reason(metRes).contains("ne se modifie jamais"))
            #expect(try await call(app, .PATCH, path, #"{"activityCategoryID":"\#(UUID())"}"#, token: t).status == .notFound)
            #expect(try await call(app, .PATCH, "backoffice/activity-types/\(UUID())", #"{"nameFr":"X"}"#, token: t).status == .notFound)
            let patched = try await call(app, .PATCH, path, #"{"difficulty":"hard","instructionsFr":null,"nameEn":"Bouldering","muscleGroupIDs":["\#(ActivityRef.legs)"]}"#, token: t)
            #expect(patched.status == .ok)
            let updated = try patched.content.decode(ActivityTypeResponseDTO.self)
            #expect(updated.difficulty == .hard && updated.instructionsFr == nil && updated.nameEn == "Bouldering"
                    && updated.muscleGroups.map(\.id) == [ActivityRef.legs] && updated.met == dec("5.8") && updated.nameFr == "Escalade en salle")
            #expect(try await actionCount(app, "update", target: created.id) == 1)
            // Archivé : plus proposé dans l'app, journalisé `archive` ; désarchivé : `update`
            #expect(try await call(app, .PATCH, path, #"{"isArchived":true}"#, token: t).status == .ok)
            #expect(try await actionCount(app, "archive", target: created.id) == 1)
            let userTypes = try await call(app, .GET, "appios/activity-types", token: try token(app, for: user)).content.decode([ActivityTypeResponseDTO].self)
            #expect(!userTypes.contains { $0.id == created.id })
            #expect(try await list("?archived=true").items.map(\.id) == [created.id])
            #expect(try await list("?archived=all").metadata.total == (try await count(app, "SELECT COUNT(*) AS n FROM activity_type")))
            #expect(try await call(app, .PATCH, path, #"{"isArchived":false}"#, token: t).status == .ok)
            #expect(try await actionCount(app, "update", target: created.id) == 2)

            // RG46 : jamais utilisé, supprimé avec ses liens ; utilisé, archivé
            let deleted = try await call(app, .DELETE, path, token: t).content.decode(DeletionOutcomeDTO.self)
            #expect(deleted.outcome == .deleted)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity_type_muscle_group WHERE id_activity_type = \(bind: created.id)") == 0)
            #expect(try await call(app, .GET, path, token: t).status == .notFound)
            #expect(try await actionCount(app, "delete", target: created.id) == 1)
            try await insertActivity(app, user: user, ActivityRef.run, at: "2026-12-01T07:00:00Z", minutes: 30)
            let archived = try await call(app, .DELETE, "backoffice/activity-types/\(ActivityRef.run)", token: t).content.decode(DeletionOutcomeDTO.self)
            #expect(archived.outcome == .archived)
            #expect(try await call(app, .GET, "backoffice/activity-types/\(ActivityRef.run)", token: t).content.decode(ActivityTypeResponseDTO.self).isArchived)
            #expect(try await actionCount(app, "archive", target: ActivityRef.run) == 1)
            #expect(try await call(app, .DELETE, "backoffice/activity-types/\(UUID())", token: t).status == .notFound)
            // Le code d'un type supprimé redevient libre
            #expect(try await call(app, .POST, "backoffice/activity-types", "{" + climbing + #","met":5.8}"#, token: t).status == .created)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM admin_action WHERE target_kind = 'activity_type'") == 9)
        }
    }
}
