import Fluent
import Foundation
import NIOCore
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests du lot G, statistiques du back-office et export CSV (contrat memoire-claude/a-faire/contrat-objectifs-admin-2026-12-04.md).
// Ils font partie de la suite « Socle avec base de test ». L'horloge des tests vaut le mercredi 2/12/2026 à 10 h UTC.
extension ZakFitAPITests {
    func insertLogin(_ app: Application, _ user: User, at text: String) async throws {
        try await (app.db as! any SQLDatabase).raw("""
            INSERT INTO login_event (id_login_event, logged_in_at, id_user)
            VALUES (\(bind: UUID()), \(bind: instant(text)), \(bind: try user.requireID()))
            """).run()
    }

    /// Consentement actif et profil de santé insérés en SQL
    func insertHealthProfile(_ app: Application, _ user: User, birthYear: Int?, sex: String?, orientation: String?) async throws {
        let sql = app.db as! any SQLDatabase
        let userID = try user.requireID()
        try await sql.raw("""
            INSERT INTO health_consent (id_health_consent, text_version, granted_at, id_user)
            VALUES (\(bind: UUID()), '2026-11-v1', \(bind: Self.now), \(bind: userID))
            """).run()
        try await sql.raw("""
            INSERT INTO health_profile (id_health_profile, birth_year, sex, goal_orientation, updated_at, id_user)
            VALUES (\(bind: UUID()), \(bind: birthYear), \(bind: sex), \(bind: orientation), \(bind: Self.now), \(bind: userID))
            """).run()
    }

    func withdrawConsentInSQL(_ app: Application, _ user: User) async throws {
        try await (app.db as! any SQLDatabase).raw("""
            UPDATE health_consent SET withdrawn_at = \(bind: Self.now) WHERE id_user = \(bind: try user.requireID())
            """).run()
    }

    func stats(_ app: Application, token t: String, _ query: String) async throws -> AdminStatsResponseDTO {
        let res = try await call(app, .GET, "backoffice/stats\(query)", token: t)
        #expect(res.status == .ok, "\(query) \(res.body.string)")
        return try res.content.decode(AdminStatsResponseDTO.self)
    }

    // MARK: - Masquage RG47 et cellules CSV (sans base)

    @Test("RG47 : 16 profils sans masquage ; 4 dans une tranche → elle et le plus petit autre groupe non vide masqués ; total sous 5")
    func statsMaskingRule() {
        typealias Group = AdminStatsResponseDTO.DistributionGroup
        let ages = AdminStatsService.ageBands
        // Démo de base : 5/6/5, rien n'est masqué
        #expect(AdminStatsService.distribution(ages, counts: ["18-29": 5, "30-44": 6, "45+": 5])
                == .init(total: 16, masked: false, groups: [.init(key: "18-29", count: 5, masked: false),
                                                            .init(key: "30-44", count: 6, masked: false),
                                                            .init(key: "45+", count: 5, masked: false)]))
        // Une personne de 18-29 ans en moins : 18-29 masqué, et 45+ (5, le plus petit autre groupe non vide) ; total 15 affiché
        #expect(AdminStatsService.distribution(ages, counts: ["18-29": 4, "30-44": 6, "45+": 5])
                == .init(total: 15, masked: false, groups: [.init(key: "18-29", count: nil, masked: true),
                                                            .init(key: "30-44", count: 6, masked: false),
                                                            .init(key: "45+", count: nil, masked: true)]))
        // Un groupe vide (0) est affiché et n'est pas le « plus petit groupe non vide »
        #expect(AdminStatsService.distribution(ages, counts: ["18-29": 3, "45+": 9]).groups
                == [Group(key: "18-29", count: nil, masked: true), Group(key: "30-44", count: 0, masked: false),
                    Group(key: "45+", count: nil, masked: true)])
        // Deux groupes déjà masqués : aucun masquage de plus
        #expect(AdminStatsService.distribution(ages, counts: ["18-29": 2, "30-44": 3, "45+": 10]).groups.map(\.masked) == [true, true, false])
        // Égalité : le premier dans l'ordre
        #expect(AdminStatsService.distribution(["lose", "maintain", "gain"], counts: ["lose": 1, "maintain": 7, "gain": 7]).groups.map(\.masked)
                == [true, true, false])
        // Total sous 5 : tout est masqué, total compris ; total nul aussi
        #expect(AdminStatsService.distribution(["female", "male"], counts: ["female": 3, "male": 1])
                == .init(total: nil, masked: true, groups: [.init(key: "female", count: nil, masked: true),
                                                            .init(key: "male", count: nil, masked: true)]))
        #expect(AdminStatsService.distribution(["female", "male"], counts: [:]).total == nil)
        #expect(AdminStatsService.distribution(["female", "male"], counts: ["female": 5]).groups.map(\.count) == [5, 0])
    }

    @Test("CSV : guillemets RFC 4180, apostrophe devant =, +, -, @, tabulation et retour chariot, rien d'autre de modifié")
    func exportCellRule() {
        #expect(ExportService.cell("Porc, côte grillée/poêlée") == #""Porc, côte grillée/poêlée""#)
        #expect(ExportService.cell(#"Le "vrai" pain"#) == #""Le ""vrai"" pain""#)
        #expect(ExportService.cell("deux\nlignes") == "\"deux\nlignes\"")
        #expect(ExportService.cell("a\r\nb") == "\"a\r\nb\"")
        #expect(ExportService.cell("=SUM(A1)") == "'=SUM(A1)")
        #expect(ExportService.cell("+33") == "'+33")
        #expect(ExportService.cell("-1") == "'-1")
        #expect(ExportService.cell("@cmd") == "'@cmd")
        #expect(ExportService.cell(#"=HYPERLINK("x", "y")"#) == #""'=HYPERLINK(""x"", ""y"")""#)
        // Tabulation et retour chariot en tête : apostrophe aussi (décision du 04/12), puis guillemets pour \r
        #expect(ExportService.cell("\t=1+1") == "'\t=1+1")
        #expect(ExportService.cell("\r=1+1") == "\"'\r=1+1\"")
        #expect(ExportService.cell("\r\n@x") == "\"'\r\n@x\"")
        #expect(ExportService.cell("a\tb") == "a\tb")
        for plain in ["Oeuf cru", "100.00", "2026-11-27T06:30:00Z", "", "a=b", "1 œuf moyen (calibre US « large »)"] {
            #expect(ExportService.cell(plain) == plain)
        }
    }

    // MARK: - Statistiques

    @Test("Statistiques : 401 sans jeton, 403 pour un compte user, 400 pour une plage ou une granularité invalide")
    func backofficeStatsAccess() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "u@example.com")
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let ok = "?from=2026-11-01&to=2026-11-29"
            try await app.testing().test(.GET, "backoffice/stats\(ok)", afterResponse: { res in
                #expect(res.status == .unauthorized)
            })
            let refused = try await call(app, .GET, "backoffice/stats\(ok)", token: try token(app, for: user))
            #expect(refused.status == .forbidden && reason(refused) == "Accès réservé aux administrateurs.")
            let adminToken = try token(app, for: admin)
            for bad in ["", "?from=2026-11-01", "?to=2026-11-29", "?from=2026-11-29&to=2026-11-01", "?from=2025-11-28&to=2026-11-29",
                        "?from=2026-11-31&to=2026-12-01", "\(ok)&granularity=year", "\(ok)&granularity=WEEK"] {
                #expect(try await call(app, .GET, "backoffice/stats\(bad)", token: adminToken).status == .badRequest, "\(bad)")
            }
            // 366 jours : accepté ; granularité par défaut : week
            let year = try await stats(app, token: adminToken, "?from=2025-11-30&to=2026-11-30")
            #expect(year.granularity == .week && year.minGroupSize == 5)
        }
    }

    @Test("Statistiques : comptes user seulement, connexions RG53, repas, séances, objectifs, 90-110 % (2 195,99 hors, 2 684,00 dans), séries C7")
    func backofficeStatsAggregates() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let adminToken = try token(app, for: admin)
            let a = try await makeUser(app, email: "a@example.com")
            let b = try await makeUser(app, email: "b@example.com", status: .blocked)
            let c = try await makeUser(app, email: "c@example.com")
            let d = try await makeUser(app, email: "d@example.com", status: .suspended)
            // Blocage échu : compté comme actif (RG06)
            let e = try await makeUser(app, email: "e@example.com", status: .blocked, blockedUntil: instant("2026-12-01T00:00:00Z"))
            try await backdateAccount(app, a, to: "2026-11-01T10:00:00Z")
            try await backdateAccount(app, b, to: "2026-11-24T23:30:00Z")
            // 29/11 en jour UTC, mais déjà le 30/11 à Paris : premier jour local du compte = 30/11
            try await backdateAccount(app, c, to: "2026-11-29T23:30:00Z")
            try await backdateAccount(app, e, to: "2026-10-01T10:00:00Z")

            // Connexions : bornes en jours UTC, celles de l'administrateur ne comptent pas
            for at in ["2026-11-23T08:00:00Z", "2026-11-25T08:00:00Z", "2026-11-29T23:59:59Z", "2026-11-30T00:00:00Z"] {
                try await insertLogin(app, a, at: at)
            }
            try await insertLogin(app, b, at: "2026-11-22T23:59:59Z")
            try await insertLogin(app, b, at: "2026-11-24T12:00:00Z")
            for at in ["2026-11-26T08:00:00Z", "2026-11-27T08:00:00Z", "2026-11-28T08:00:00Z"] { try await insertLogin(app, e, at: at) }
            try await insertLogin(app, admin, at: "2026-11-24T08:00:00Z")

            // Objectifs caloriques : 2 440 depuis le 20/11 pour A et C ; B en mode calculé sans version ; l'admin ne compte pas
            app.clock = FixedClock(instant: instant("2026-11-20T10:00:00Z"))
            for user in [a, c, admin] {
                #expect(try await putGoal(app, token: try token(app, for: user), #"{"mode":"manual","manualKcal":2440,"macrosCustom":false}"#).status == .ok)
            }
            app.clock = FixedClock(instant: Self.now)
            try await sql.raw("""
                INSERT INTO calorie_goal (id_calorie_goal, mode, manual_kcal, protein_g_target, carbs_g_target, fat_g_target,
                                          macros_custom, updated_at, id_user)
                VALUES (\(bind: UUID()), 'computed', NULL, 100, 250, 70, FALSE, \(bind: Self.now), \(bind: try b.requireID()))
                """).run()

            // Repas
            try await insertMeal(app, user: a, "2026-11-22", kcal: "2440.00")
            try await insertMeal(app, user: a, "2026-11-23", kcal: "2195.99")
            try await insertMeal(app, user: a, "2026-11-24", kcal: "2684.00")
            try await insertMeal(app, user: a, "2026-11-25", kcal: "1000.00", type: "breakfast")
            try await insertMeal(app, user: a, "2026-11-25", kcal: "1196.00", type: "dinner")
            try await insertMeal(app, user: b, "2026-11-24", kcal: "2440.00", type: "snack")
            // Avant le premier jour local du compte : pas de cible, même si une version existe
            try await insertMeal(app, user: c, "2026-11-29", kcal: "2440.00", type: "breakfast")
            try await insertMeal(app, user: c, "2026-11-30", kcal: "2440.00")
            try await insertMeal(app, user: admin, "2026-11-24", kcal: "2440.00")

            // Séances : l'ignorée et celles de l'administrateur ne comptent pas
            try await insertActivity(app, user: a, ActivityRef.run, at: "2026-11-23T08:00:00Z", minutes: 30, kcal: "291")
            try await insertActivity(app, user: a, ActivityRef.yoga, at: "2026-11-24T08:00:00Z", minutes: 20)
            try await insertActivity(app, user: a, ActivityRef.run, at: "2026-11-25T08:00:00Z", minutes: 50, ignored: true)
            try await insertActivity(app, user: b, ActivityRef.briskWalk, at: "2026-11-24T08:00:00Z", minutes: 40, kcal: "150")
            try await insertActivity(app, user: b, ActivityRef.briskWalk, at: "2026-11-26T08:00:00Z", minutes: 40, kcal: "150")
            try await insertActivity(app, user: c, ActivityRef.run, at: "2026-11-29T22:30:00Z", minutes: 30, kcal: "350")
            try await insertActivity(app, user: admin, ActivityRef.run, at: "2026-11-24T08:00:00Z", minutes: 30, kcal: "291")

            // Objectifs d'activité
            try await insertGoal(app, a, "minutes", "day", 30, from: "2026-11-23")
            try await insertGoal(app, a, "kcal", "session", 300, category: ActivityRef.cardio, from: "2026-11-23")
            try await insertGoal(app, b, "sessions", "week", 2, category: ActivityRef.walking)
            try await insertGoal(app, c, "kcal", "session", 300, category: ActivityRef.cardio)
            try await insertGoal(app, d, "minutes", "week", 60, from: "2026-11-01", to: "2026-11-20")
            try await insertGoal(app, admin, "minutes", "day", 30, from: "2026-11-23")

            let week = try await stats(app, token: adminToken, "?from=2026-11-23&to=2026-11-29&granularity=week")
            #expect(week.from == LocalDate("2026-11-23") && week.to == LocalDate("2026-11-29") && week.minGroupSize == 5)
            #expect(week.users == .init(total: 5, registeredInPeriod: 2, activeInPeriod: 3,
                                        byStatus: .init(active: 3, blocked: 1, suspended: 1)))
            // 7 connexions pour 3 comptes actifs : 2,33 → 2,3
            #expect(week.logins == .init(total: 7, averagePerActiveUser: Decimal(string: "2.3")!))
            #expect(week.meals.total == 6)
            #expect(week.meals.byType.map { "\($0.key) \($0.count)" } == ["breakfast 2", "lunch 2", "dinner 1", "snack 1"])
            #expect(week.activities.total == 5 && week.activities.totalMinutes == 160)
            #expect(week.activities.byCategory.map { "\($0.code) \($0.count) \($0.minutes)" }
                    == ["cardio 2 60", "walking 2 80", "yoga 1 20", "sports 0 0", "strength 0 0"])
            #expect(week.activities.byCategory.first?.activityCategoryID == ActivityRef.cardio)
            // Jours saisis : A 23, 24, 25 ; B 24 ; C 29. Dans l'objectif : A 24 (2 684,00) et A 25 (2 196,00) ;
            // A 23 (2 195,99) hors ; B sans version ; C avant son premier jour local
            // Objectifs d'activité : A par jour, 7 jours clos, atteint le 23 ; A par séance, 291 < 300 ; B par semaine,
            // 2 séances de marche ; C par séance, 350 le 29 ; l'objectif de D est clos avant la plage
            #expect(week.goals == .init(calorieGoalModes: .init(computed: 1, manual: 2), usersWithActivityGoals: 3,
                                        activityGoalPeriodsEvaluated: 10, activityGoalPeriodsReached: 3,
                                        loggedDays: 5, loggedDaysWithinCalorieTarget: 2))
            #expect(week.series == [.init(periodStart: LocalDate("2026-11-23")!, registrations: 2, logins: 7, activeUsers: 3,
                                          meals: 6, activities: 5)])

            // Plage du mercredi 25/11 au mercredi 2/12 : semaines entières (C7), la semaine en cours n'est pas close
            let shifted = try await stats(app, token: adminToken, "?from=2026-11-25&to=2026-12-02")
            #expect(shifted.granularity == .week)
            #expect(shifted.users.registeredInPeriod == 2)
            #expect(shifted.logins == .init(total: 6, averagePerActiveUser: 3))
            // A par jour : 25/11 au 1/12 (le 2/12 n'est pas clos), jamais atteint ; B : semaine du 23/11 ; C : le 29
            #expect(shifted.goals == .init(calorieGoalModes: .init(computed: 1, manual: 2), usersWithActivityGoals: 3,
                                           activityGoalPeriodsEvaluated: 9, activityGoalPeriodsReached: 2,
                                           loggedDays: 3, loggedDaysWithinCalorieTarget: 2))
            #expect(shifted.series == [
                .init(periodStart: LocalDate("2026-11-23")!, registrations: 2, logins: 7, activeUsers: 3, meals: 6, activities: 5),
                .init(periodStart: LocalDate("2026-11-30")!, registrations: 1, logins: 1, activeUsers: 1, meals: 1, activities: 0),
            ])

            let day = try await stats(app, token: adminToken, "?from=2026-11-24&to=2026-11-24&granularity=day")
            #expect(day.series == [.init(periodStart: LocalDate("2026-11-24")!, registrations: 1, logins: 1, activeUsers: 1,
                                         meals: 2, activities: 2)])
            let month = try await stats(app, token: adminToken, "?from=2026-11-15&to=2026-12-02&granularity=month")
            #expect(month.series.map { "\($0.periodStart) \($0.registrations) \($0.logins)" }
                    == ["2026-11-01 3 9", "2026-12-01 1 0"])

            // RG45 : aucun identifiant ni email de compte dans la réponse
            let raw = try await call(app, .GET, "backoffice/stats?from=2026-11-23&to=2026-11-29", token: adminToken).body.string
            for user in [a, b, c, d, e, admin] {
                let id = try user.requireID().uuidString
                #expect(!raw.contains(id) && !raw.contains(id.lowercased()))
                #expect(!raw.contains(user.email))
            }
        }
    }

    @Test("Statistiques, répartitions RG47 : 16 profils sans masquage ; un de moins dans 18-29 ; consentement actif et rôle user seulement")
    func backofficeStatsDistributions() async throws {
        try await withAuthApp { app in
            let admin = try await makeUser(app, email: "admin@example.com", role: .admin)
            let adminToken = try token(app, for: admin)
            // Âges en 2026 : 18-29 (2008 et 1997 aux bornes), 30-44 (1996 et 1982), 45+ (1981)
            let years = [2008, 1997, 2000, 2000, 2000, 1996, 1982, 1990, 1990, 1990, 1990, 1981, 1960, 1960, 1960, 1960]
            let orientations = ["lose", "lose", "lose", "lose", "lose", "lose", "maintain", "maintain", "maintain", "maintain",
                                "maintain", "gain", "gain", "gain", "gain", "gain"]
            var people: [User] = []
            for (index, year) in years.enumerated() {
                let user = try await makeUser(app, email: "p\(index)@example.com")
                try await insertHealthProfile(app, user, birthYear: year, sex: index % 2 == 0 ? "female" : "male",
                                              orientation: orientations[index])
                people.append(user)
            }
            // Ne comptent pas : un administrateur, un consentement retiré
            try await insertHealthProfile(app, admin, birthYear: 2000, sex: "male", orientation: "gain")
            let withdrawn = try await makeUser(app, email: "retrait@example.com")
            try await insertHealthProfile(app, withdrawn, birthYear: 2000, sex: "male", orientation: "gain")
            try await withdrawConsentInSQL(app, withdrawn)

            let query = "?from=2026-11-01&to=2026-11-29"
            let full = try await stats(app, token: adminToken, query).distributions
            #expect(full.ageBands == .init(total: 16, masked: false, groups: [
                .init(key: "18-29", count: 5, masked: false), .init(key: "30-44", count: 6, masked: false),
                .init(key: "45+", count: 5, masked: false)]))
            #expect(full.sex == .init(total: 16, masked: false, groups: [
                .init(key: "female", count: 8, masked: false), .init(key: "male", count: 8, masked: false)]))
            #expect(full.goalOrientation == .init(total: 16, masked: false, groups: [
                .init(key: "lose", count: 6, masked: false), .init(key: "maintain", count: 5, masked: false),
                .init(key: "gain", count: 5, masked: false)]))

            // Une personne de 18-29 ans retire son consentement : 18-29 masqué, et 45+ ; total 15 affiché
            try await withdrawConsentInSQL(app, people[2])
            // Profil sans année de naissance ni orientation : compté dans le sexe seulement (H23)
            let partial = try await makeUser(app, email: "partiel@example.com")
            try await insertHealthProfile(app, partial, birthYear: nil, sex: "female", orientation: nil)
            let res = try await call(app, .GET, "backoffice/stats\(query)", token: adminToken)
            let masked = try res.content.decode(AdminStatsResponseDTO.self).distributions
            #expect(masked.ageBands == .init(total: 15, masked: false, groups: [
                .init(key: "18-29", count: nil, masked: true), .init(key: "30-44", count: 6, masked: false),
                .init(key: "45+", count: nil, masked: true)]))
            #expect(masked.sex.total == 16 && masked.sex.groups.map(\.count) == [8, 8])
            #expect(masked.goalOrientation.total == 15 && masked.goalOrientation.groups.map(\.count) == [5, 5, 5])
            // count et total masqués sont écrits à null, pas omis
            func distribution(_ res: TestingHTTPResponse, _ name: String) throws -> [String: Any] {
                try #require((try jsonObject(res)["distributions"] as? [String: Any])?[name] as? [String: Any])
            }
            let ageGroups = try #require(try distribution(res, "ageBands")["groups"] as? [[String: Any]])
            #expect(ageGroups.first?["count"] is NSNull && ageGroups.first?.count == 3)

            // Moins de 5 profils : chaque répartition est masquée entièrement
            for user in people.dropFirst(4) + [partial] { try await withdrawConsentInSQL(app, user) }
            let few = try await call(app, .GET, "backoffice/stats\(query)", token: adminToken)
            let small = try few.content.decode(AdminStatsResponseDTO.self).distributions
            for distribution in [small.ageBands, small.sex, small.goalOrientation] {
                #expect(distribution.total == nil && distribution.masked)
                #expect(distribution.groups.allSatisfy { $0.count == nil && $0.masked })
            }
            #expect(try distribution(few, "sex")["total"] is NSNull)
        }
    }

    // MARK: - Export CSV

    @Test("Export CSV : en-tête et exemple exacts, virgule entre guillemets, cellule = préfixée, unknown sans kcal, ignorée absente, RG09")
    func exportCSV() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            let user = try await makeUser(app, email: "export@example.com")
            let other = try await makeUser(app, email: "export-autre@example.com")
            let t = try token(app, for: user)
            let userID = try user.requireID()

            func meal(_ owner: User, _ day: String, _ type: String, created: String) async throws -> UUID {
                let id = UUID()
                try await sql.raw("""
                    INSERT INTO meal (id_meal, meal_type, eaten_on, origin, created_at, updated_at, id_user)
                    VALUES (\(bind: id), \(bind: type), \(bind: LocalDate(day)!), 'manual', \(bind: instant(created)),
                            \(bind: instant(created)), \(bind: try owner.requireID()))
                    """).run()
                return id
            }
            func item(_ mealID: UUID, food: UUID, portion: UUID? = nil, count: String? = nil, grams: String,
                      _ kcal: String, _ protein: String, _ carbs: String, _ fat: String) async throws {
                try await sql.raw("""
                    INSERT INTO meal_item (id_meal_item, quantity_g, portion_count, kcal, protein_g, carbs_g, fat_g, id_meal,
                                           id_food, id_food_portion)
                    VALUES (\(bind: UUID()), \(bind: dec(grams)), \(bind: count.map { dec($0) }), \(bind: dec(kcal)),
                            \(bind: dec(protein)), \(bind: dec(carbs)), \(bind: dec(fat)), \(bind: mealID), \(bind: food),
                            \(bind: portion))
                    """).run()
            }
            // Aliment personnel au nom piégé (injection de formule)
            let trap = UUID()
            try await sql.raw("""
                INSERT INTO food (id_food, name_fr, kcal_100g, protein_100g, carbs_100g, fat_100g, created_at, id_user)
                VALUES (\(bind: trap), '=SUM(A1)', 50, 1, 2, 3, \(bind: Self.now), \(bind: userID))
                """).run()

            let breakfast = try await meal(user, "2026-11-27", "breakfast", created: "2026-11-27T07:00:00Z")
            try await item(breakfast, food: Ref.egg, portion: Ref.eggPortion, count: "2", grams: "100", "140", "12.8", "0.06", "9.83")
            let lunch = try await meal(user, "2026-11-27", "lunch", created: "2026-11-27T11:00:00Z")
            try await item(lunch, food: Ref.porkChop, grams: "150", "316.5", "44.4", "0", "15.45")
            let dinner = try await meal(user, "2026-11-28", "dinner", created: "2026-11-28T19:00:00Z")
            try await item(dinner, food: trap, grams: "100", "50", "1", "2", "3")
            // Hors plage, et repas d'un autre compte : absents
            let later = try await meal(user, "2026-11-30", "lunch", created: "2026-11-30T11:00:00Z")
            try await item(later, food: Ref.rice, grams: "100", "155", "3.31", "33.2", "0.7")
            let foreign = try await meal(other, "2026-11-27", "lunch", created: "2026-11-27T11:00:00Z")
            try await item(foreign, food: Ref.banana, grams: "118", "103.37", "1.25", "23.25", "0")

            try await sql.raw("""
                INSERT INTO activity (id_activity, performed_at, performed_on, duration_min, kcal, kcal_status, source,
                                      created_at, updated_at, id_user, id_activity_type)
                VALUES (\(bind: UUID()), \(bind: instant("2026-11-27T06:30:00Z")), \(bind: LocalDate("2026-11-27")!), 30, 290.50,
                        'estimated', 'manual', \(bind: Self.now), \(bind: Self.now), \(bind: userID), \(bind: ActivityRef.run))
                """).run()
            try await insertActivity(app, user: user, ActivityRef.yoga, at: "2026-11-28T08:00:00Z", minutes: 20)
            try await insertActivity(app, user: user, ActivityRef.run, at: "2026-11-28T09:00:00Z", minutes: 45, ignored: true)
            try await insertActivity(app, user: other, ActivityRef.hiit, at: "2026-11-27T08:00:00Z", minutes: 25, kcal: "300")

            let header = "record_type,date,meal_type,food_name,quantity_g,portion_label,portion_count,kcal,protein_g,carbs_g,fat_g,activity_type,activity_category,performed_at,duration_min,kcal_status,source"
            let eggLine = "meal_item,2026-11-27,breakfast,Oeuf cru,100.00,1 œuf moyen (calibre US « large »),2.00,140.00,12.80,0.06,9.83,,,,,,"
            let porkLine = #"meal_item,2026-11-27,lunch,"Porc, côte grillée/poêlée",150.00,,,316.50,44.40,0.00,15.45,,,,,,"#
            let runLine = "activity,2026-11-27,,,,,,290.50,,,,Course modérée (~10 km/h),Cardio,2026-11-27T06:30:00Z,30,estimated,manual"
            let trapLine = "meal_item,2026-11-28,dinner,'=SUM(A1),100.00,,,50.00,1.00,2.00,3.00,,,,,,"
            let yogaLine = "activity,2026-11-28,,,,,,,,,,Yoga,Yoga et souplesse,2026-11-28T08:00:00Z,20,unknown,manual"

            func export(_ query: String) async throws -> TestingHTTPResponse {
                try await call(app, .GET, "appios/export\(query)", token: t)
            }
            let all = try await export("?from=2026-11-23&to=2026-11-29&content=all")
            #expect(all.status == .ok)
            #expect(all.headers.first(name: .contentType) == "text/csv; charset=utf-8")
            #expect(all.headers.first(name: .contentDisposition) == #"attachment; filename="zakfit-2026-11-23-2026-11-29.csv""#)
            #expect(all.body.string == [header, eggLine, porkLine, runLine, trapLine, yogaLine].map { $0 + "\r\n" }.joined())

            let meals = try await export("?from=2026-11-23&to=2026-11-29&content=meals")
            #expect(meals.body.string == [header, eggLine, porkLine, trapLine].map { $0 + "\r\n" }.joined())
            let activities = try await export("?from=2026-11-28&to=2026-11-28&content=activities")
            #expect(activities.body.string == [header, yogaLine].map { $0 + "\r\n" }.joined())
            #expect(activities.headers.first(name: .contentDisposition) == #"attachment; filename="zakfit-2026-11-28-2026-11-28.csv""#)
            // Noms en anglais
            let english = try await export("?from=2026-11-27&to=2026-11-27&content=all&lang=en").body.string
            #expect(english.contains("meal_item,2026-11-27,breakfast,\"Egg, raw\",100.00,1 medium egg (US large),2.00,"))
            #expect(english.contains(",Moderate run (~10 km/h),Cardio,2026-11-27T06:30:00Z,30,estimated,manual\r\n"))
            // Plage vide : l'en-tête seul
            #expect(try await export("?from=2026-12-01&to=2026-12-02&content=all").body.string == header + "\r\n")
            // RG09 : l'autre compte n'exporte que ses propres données
            let theirs = try await call(app, .GET, "appios/export?from=2026-11-23&to=2026-11-29&content=all",
                                        token: try token(app, for: other)).body.string
            #expect(theirs.hasPrefix("\(header)\r\nmeal_item,2026-11-27,lunch,\"Banane, chair sans peau, crue\",118.00,"))
            #expect(!theirs.contains("Oeuf") && !theirs.contains("SUM") && theirs.contains("HIIT"))

            for bad in ["?from=2026-11-23&to=2026-11-29", "?from=2026-11-23&to=2026-11-29&content=pdf", "?to=2026-11-29&content=all",
                        "?from=2026-11-29&to=2026-11-23&content=all", "?from=2025-11-23&to=2026-11-29&content=all",
                        "?from=2026-11-23&to=2026-11-29&content=all&lang=de"] {
                #expect(try await export(bad).status == .badRequest, "\(bad)")
            }
            try await app.testing().test(.GET, "appios/export?from=2026-11-23&to=2026-11-29&content=all", afterResponse: { res in
                #expect(res.status == .unauthorized)
            })
        }
    }
}
