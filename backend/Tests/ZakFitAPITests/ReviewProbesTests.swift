import Fluent
import Foundation
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests de régression nés des sondes de la relecture indépendante du 04/12 (memoire-claude/a-faire/relecture-2026-12-04.md) :
// I1, I2 et M1, corrigés le 04/12, et les index uniques sous concurrence. Ils font partie de la suite « Socle avec base de test ».
extension ZakFitAPITests {
    /// Requête en mode simulé, sans dépendre d'un serveur : utilisable en parallèle avec `async let`
    func sendStatus(_ tester: any TestingApplicationTester, _ method: HTTPMethod, _ path: String, _ body: String?,
                    token t: String) async throws -> HTTPStatus {
        var status: HTTPStatus = .internalServerError
        try await tester.test(method, path, beforeRequest: { req in
            req.headers.bearerAuthorization = .init(token: t)
            if let body {
                req.headers.contentType = .json
                req.body = ByteBuffer(string: body)
            }
        }, afterResponse: { status = $0.status })
        return status
    }

    // MARK: - AccountStatusMiddleware (I1)

    @Test("Régression I1 : un blocage échu levé par AccountStatusMiddleware n'efface pas une suspension simultanée")
    func expiredBlockLiftKeepsSimultaneousSuspension() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            let admin = try await makeUser(app, email: "sonde-admin@example.com", role: .admin)
            let ta = try token(app, for: admin)
            let user = try await makeUser(app, email: "sonde-compte@example.com")
            let userID = try user.requireID()
            let tu = try token(app, for: user)
            let tester = try app.testing()

            let rounds = 20
            var lost = 0
            for round in 0..<rounds {
                // Blocage échu depuis une minute, pas encore levé
                try await sql.raw("""
                    UPDATE `user` SET status = 'blocked', blocked_until = \(bind: Self.now.addingTimeInterval(-60))
                    WHERE id_user = \(bind: userID)
                    """).run()
                async let suspend = sendStatus(tester, .PATCH, "backoffice/users/\(userID)/status", #"{"status":"suspended"}"#, token: ta)
                async let r1 = sendStatus(tester, .GET, "appios/activity-goals", nil, token: tu)
                async let r2 = sendStatus(tester, .GET, "appios/activity-goals", nil, token: tu)
                async let r3 = sendStatus(tester, .GET, "appios/activity-goals", nil, token: tu)
                let (adminStatus, s1, s2, s3) = try await (suspend, r1, r2, r3)
                #expect(adminStatus == .ok, "tour \(round)")
                for s in [s1, s2, s3] { #expect([.ok, .forbidden].contains(s), "tour \(round) : \(s)") }
                let stored = try await sql.raw("SELECT status FROM `user` WHERE id_user = \(bind: userID)").first()?
                    .decode(column: "status", as: String.self)
                // Le journal dit « suspend » : le compte doit l'être
                if stored != "suspended" { lost += 1 }
            }
            // Avant la correction : 19 suspensions perdues sur 20
            #expect(lost == 0, "\(lost) suspension(s) perdue(s) sur \(rounds) tours")
        }
    }

    @Test("Régression I1 bis : la levée d'un blocage échu (middleware et connexion) ne touche qu'un compte encore bloqué")
    func expiredBlockLiftOnlyTouchesBlockedAccount() async throws {
        // La course de la connexion (lecture du compte, mot de passe, écriture) dure une à deux millisecondes avec
        // bcrypt au coût 4 : on ne l'atteint pas de façon fiable. On vérifie donc la fonction commune elle-même,
        // que la connexion et AccountStatusMiddleware appellent toutes les deux.
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "sonde-levee@example.com", status: .blocked,
                                          blockedUntil: Self.now.addingTimeInterval(-60))
            let userID = try user.requireID()
            // Un administrateur a suspendu le compte après sa lecture par la connexion
            user.status = .suspended
            user.blockedUntil = nil
            try await user.save(on: app.db)
            let afterSuspension = try await User.liftExpiredBlock(userID: userID, now: Self.now, on: app.db)
            #expect(afterSuspension?.status == .suspended)

            // Nouveau blocage, plus long : il n'est pas levé avant son échéance
            user.status = .blocked
            user.blockedUntil = Self.now.addingTimeInterval(3600)
            try await user.save(on: app.db)
            let stillBlocked = try await User.liftExpiredBlock(userID: userID, now: Self.now, on: app.db)
            #expect(stillBlocked?.status == .blocked)

            // Blocage échu : levé
            user.blockedUntil = Self.now.addingTimeInterval(-1)
            try await user.save(on: app.db)
            let lifted = try await User.liftExpiredBlock(userID: userID, now: Self.now, on: app.db)
            #expect(lifted?.status == .active)
            #expect(lifted?.blockedUntil == nil)

            // Connexion d'un compte au blocage échu : 200, compte actif
            try await sqlBlock(app, userID: userID, until: Self.now.addingTimeInterval(-60))
            try await app.testing(method: .running(port: 0)).test(.POST, "auth/login", beforeRequest: { req in
                req.headers.contentType = .json
                req.body = ByteBuffer(string: #"{"email":"sonde-levee@example.com","password":"\#(Self.password)"}"#)
            }, afterResponse: { res in
                #expect(res.status == .ok, "\(res.status) \(res.body.string)")
            })
            #expect(try await User.find(userID, on: app.db)?.status == .active)
        }
    }

    private func sqlBlock(_ app: Application, userID: UUID, until: Date) async throws {
        try await (app.db as! any SQLDatabase).raw("""
            UPDATE `user` SET status = 'blocked', blocked_until = \(bind: until) WHERE id_user = \(bind: userID)
            """).run()
    }

    // MARK: - RG52 et amendement C4 (I2)

    @Test("Régression I2 : mode saisi à cible égale, puis retrait du consentement : le jour garde une cible")
    func manualSwitchAtSameTargetThenWithdrawal() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "sonde-c4@example.com")
            let userID = try user.requireID()
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            #expect(try await call(app, .PATCH, "appios/health-profile", Self.zakProfile, token: t).status == .ok)
            #expect(try await weighIn(app, token: t, "2026-11-30", "86.40").status == .created)
            #expect(try await putGoal(app, token: t, Self.computedBody).status == .ok)
            // Version calculée du jour : 2 440
            #expect(try await count(app, """
                SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g USING (id_calorie_goal)
                WHERE g.id_user = \(bind: userID) AND h.mode = 'computed' AND h.kcal_target = 2440
                """) == 1)

            // Passage en mode saisi à la même cible : la version du jour passe en mode saisi (amendement C4)
            #expect(try await putGoal(app, token: t, #"{"mode":"manual","manualKcal":2440,"macrosCustom":false}"#).status == .ok)
            #expect(try await call(app, .PATCH, "appios/health-consents/withdraw", nil, token: t).status == .ok)

            let goal = try await call(app, .GET, "appios/calorie-goal", nil, token: t)
            let body = try goal.content.decode(CalorieGoalResponseDTO.self)
            #expect(body.mode == .manual && body.effectiveKcal == 2440)

            let dashboard = try await call(app, .GET, "appios/dashboard", nil, token: t)
            #expect(dashboard.status == .ok)
            let target = try dashboard.content.decode(DashboardResponseDTO.self).calorieTarget
            // Aujourd'hui, l'objectif saisi vaut 2 440 : le jour doit avoir cette cible (RG52)
            #expect(target?.kcalTarget == 2440)
            #expect(target?.mode == .manual)
            // Le retrait n'a effacé que des versions calculées : la version saisie du jour reste
            #expect(try await count(app, """
                SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g USING (id_calorie_goal)
                WHERE g.id_user = \(bind: userID) AND h.mode = 'manual' AND h.kcal_target = 2440
                """) == 1)
        }
    }

    // MARK: - Contraintes uniques sous concurrence : jamais 500

    @Test("Régression : écritures simultanées sur les index uniques du sprint, jamais de 500")
    func uniqueIndexesUnderConcurrency() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            let tester = try app.testing()
            let user = try await makeUser(app, email: "sonde-uniques@example.com")
            let userID = try user.requireID()
            let t = try token(app, for: user)
            let admin = try await makeUser(app, email: "sonde-uniques-admin@example.com", role: .admin)
            let ta = try token(app, for: admin)
            try await grantConsent(app, token: t)

            for round in 0..<3 {
                // uq_weigh_in_day : deux saisies du même jour, sans confirmation
                let day = "2026-11-2\(round)"
                async let w1 = sendStatus(tester, .POST, "appios/weigh-ins", #"{"weighedOn":"\#(day)","weightKg":70}"#, token: t)
                async let w2 = sendStatus(tester, .POST, "appios/weigh-ins", #"{"weighedOn":"\#(day)","weightKg":71}"#, token: t)
                let weighs = try await [w1, w2].map(\.code).sorted()
                #expect(weighs == [201, 409], "pesées, tour \(round) : \(weighs)")

                // uq_daily_active_energy : deux imports des mêmes jours
                let days = #"{"days":[{"day":"2026-11-1\#(round)","kcal":500},{"day":"2026-11-0\#(round + 1)","kcal":600}]}"#
                async let e1 = sendStatus(tester, .POST, "appios/active-energy-days/import", days, token: t)
                async let e2 = sendStatus(tester, .POST, "appios/active-energy-days/import", days, token: t)
                let energies = try await [e1, e2].map(\.code)
                #expect(energies == [200, 200], "énergie active, tour \(round) : \(energies)")

                // uq_activity_goal : deux créations du même trio
                let goalBody = #"{"metric":"minutes","period":"week","targetValue":\#(100 + round)}"#
                async let g1 = sendStatus(tester, .POST, "appios/activity-goals", goalBody, token: t)
                async let g2 = sendStatus(tester, .POST, "appios/activity-goals", goalBody, token: t)
                let goals = try await [g1, g2].map(\.code).sorted()
                #expect(goals == [201, 409], "objectifs, tour \(round) : \(goals)")
                // Objectif du jour : supprimé, pour recommencer au tour suivant
                try await sql.raw("DELETE FROM activity_goal WHERE id_user = \(bind: userID)").run()

                // uq_reminder_setting : réglages manquants recréés par deux lectures simultanées
                try await sql.raw("DELETE FROM reminder_setting WHERE id_user = \(bind: userID)").run()
                async let r1 = sendStatus(tester, .GET, "appios/reminder-settings", nil, token: t)
                async let r2 = sendStatus(tester, .GET, "appios/reminder-settings", nil, token: t)
                let reminders = try await [r1, r2].map(\.code)
                #expect(reminders == [200, 200], "rappels, tour \(round) : \(reminders)")

                // uq_activity_type_code : deux créations du même code
                let typeBody = #"{"compendiumCode":"9900\#(round)","nameFr":"Sonde","nameEn":"Probe","met":3,"activityCategoryID":"\#(ActivityRef.cardio)"}"#
                async let a1 = sendStatus(tester, .POST, "backoffice/activity-types", typeBody, token: ta)
                async let a2 = sendStatus(tester, .POST, "backoffice/activity-types", typeBody, token: ta)
                let types = try await [a1, a2].map(\.code).sorted()
                #expect(types == [201, 409], "types d'activité, tour \(round) : \(types)")
            }
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: userID)") == 3)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM daily_active_energy WHERE id_user = \(bind: userID)") == 6)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM reminder_setting WHERE id_user = \(bind: userID)") == 4)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity_type WHERE compendium_code LIKE '9900_'") == 3)
        }
    }

    // MARK: - RG33 : identifiant Santé d'une pesée importée (M1)

    @Test("Régression M1 : un import ne pose pas sur un second jour un identifiant Santé déjà porté par une pesée du compte")
    func importDoesNotDuplicateHealthUUID() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "sonde-rg33@example.com")
            let userID = try user.requireID()
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            let a = UUID(), b = UUID()
            let first = try await call(app, .POST, "appios/weigh-ins/import", #"""
                {"weighIns":[{"healthUUID":"\#(a)","weighedOn":"2026-11-20","weightKg":80},
                             {"healthUUID":"\#(b)","weighedOn":"2026-11-21","weightKg":81}]}
                """#, token: t)
            #expect(first.status == .ok)
            // Santé renvoie l'objet b daté du 20/11 : l'objet b est déjà importé, le 21/11
            let second = try await call(app, .POST, "appios/weigh-ins/import",
                                        #"{"weighIns":[{"healthUUID":"\#(b)","weighedOn":"2026-11-20","weightKg":79}]}"#, token: t)
            #expect(second.status == .ok)
            let result = try second.content.decode(WeighInImportResultDTO.self)
            #expect(result.skippedDuplicates == 1 && result.updated == 0 && result.imported == 0)
            let carriers = try await count(app, """
                SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: userID) AND health_uuid = \(bind: b)
                """)
            #expect(carriers == 1)
            // La pesée du 20/11 garde son identifiant et son poids
            #expect(try await count(app, """
                SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: userID) AND weighed_on = '2026-11-20'
                  AND health_uuid = \(bind: a) AND weight_kg = 80
                """) == 1)

            // L'identifiant d'une pesée ignorée (importée puis supprimée), proposé un autre jour : écarté comme ignoré
            let weighIns = try await call(app, .GET, "appios/weigh-ins", nil, token: t).content.decode([WeighInResponseDTO].self)
            let carrier = try #require(weighIns.first { $0.healthUUID == b })
            #expect(try await call(app, .DELETE, "appios/weigh-ins/\(carrier.id)", nil, token: t).status == .noContent)
            let third = try await call(app, .POST, "appios/weigh-ins/import",
                                       #"{"weighIns":[{"healthUUID":"\#(b)","weighedOn":"2026-11-22","weightKg":78}]}"#, token: t)
            let ignored = try third.content.decode(WeighInImportResultDTO.self)
            #expect(ignored.skippedIgnored == 1 && ignored.imported == 0)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: userID) AND weighed_on = '2026-11-22'") == 0)
        }
    }
}
