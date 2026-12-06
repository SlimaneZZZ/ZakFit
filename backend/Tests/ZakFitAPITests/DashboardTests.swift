import Fluent
import Foundation
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests du lot D, tableau de bord et historique (contrat memoire-claude/a-faire/contrat-objectifs-admin-2026-12-04.md).
// Ils font partie de la suite « Socle avec base de test ». L'horloge des tests vaut le mercredi 2/12/2026 à 11 h à Paris.
extension ZakFitAPITests {
    func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// Un repas d'une ligne aux valeurs données, inséré en SQL (les valeurs d'une ligne sont figées, RG25)
    func insertMeal(_ app: Application, user: User, _ day: String, kcal: String, protein: String = "0", carbs: String = "0",
                    fat: String = "0", type: String = "lunch") async throws {
        let sql = app.db as! any SQLDatabase
        let mealID = UUID()
        try await sql.raw("""
            INSERT INTO meal (id_meal, meal_type, eaten_on, origin, created_at, updated_at, id_user)
            VALUES (\(bind: mealID), \(bind: type), \(bind: LocalDate(day)!), 'manual', \(bind: Self.now), \(bind: Self.now),
                    \(bind: try user.requireID()))
            """).run()
        try await sql.raw("""
            INSERT INTO meal_item (id_meal_item, quantity_g, kcal, protein_g, carbs_g, fat_g, id_meal, id_food)
            VALUES (\(bind: UUID()), 100, \(bind: dec(kcal)), \(bind: dec(protein)), \(bind: dec(carbs)), \(bind: dec(fat)),
                    \(bind: mealID), \(bind: Ref.chicken))
            """).run()
    }

    /// Une séance insérée en SQL : non renseignée (kcal nil) ou importée puis ignorée
    func insertActivity(_ app: Application, user: User, _ typeID: UUID, at text: String, minutes: Int,
                        kcal: String? = nil, ignored: Bool = false) async throws {
        let at = instant(text)
        try await (app.db as! any SQLDatabase).raw("""
            INSERT INTO activity (id_activity, performed_at, performed_on, duration_min, kcal, kcal_status, source, health_uuid,
                                  is_ignored, created_at, updated_at, id_user, id_activity_type)
            VALUES (\(bind: UUID()), \(bind: at), \(bind: LocalDate(at, in: user.zone)), \(bind: minutes), \(bind: kcal.map { dec($0) }),
                    \(bind: kcal == nil ? "unknown" : "entered"), \(bind: ignored ? "health" : "manual"),
                    \(bind: ignored ? UUID() : nil), \(bind: ignored), \(bind: Self.now), \(bind: Self.now),
                    \(bind: try user.requireID()), \(bind: typeID))
            """).run()
    }

    /// Compte créé plus tôt : la cible d'un jour n'existe qu'à partir du jour de création (décision 4 du 04/12)
    func backdateAccount(_ app: Application, _ user: User, to text: String) async throws {
        user.createdAt = instant(text)
        try await (app.db as! any SQLDatabase).raw("""
            UPDATE `user` SET created_at = \(bind: user.createdAt) WHERE id_user = \(bind: try user.requireID())
            """).run()
    }

    func dashboard(_ app: Application, token t: String, _ query: String = "") async throws -> DashboardResponseDTO {
        let res = try await call(app, .GET, "appios/dashboard\(query)", token: t)
        #expect(res.status == .ok, "\(query) \(res.body.string)")
        return try res.content.decode(DashboardResponseDTO.self)
    }

    func historySummary(_ app: Application, token t: String, _ query: String) async throws -> HistorySummaryResponseDTO {
        let res = try await call(app, .GET, "appios/history\(query)", token: t)
        #expect(res.status == .ok, "\(query) \(res.body.string)")
        return try res.content.decode(HistorySummaryResponseDTO.self)
    }

    func historyDay(_ app: Application, token t: String, _ day: String) async throws -> HistoryDayResponseDTO {
        let res = try await call(app, .GET, "appios/history/days/\(day)", token: t)
        #expect(res.status == .ok, "\(day) \(res.body.string)")
        return try res.content.decode(HistoryDayResponseDTO.self)
    }

    // MARK: - Tableau de bord (RG26, RG40, RG41, RG52)

    @Test("Tableau de bord : 756,00 face à 2 640, bilan −1 884,00, macros, aucune alerte de macro à 11 h, RG40, suggestion 726,25 kcal")
    func dashboardOracle() async throws {
        try await withAuthApp { app in
            let zak = try await makeUser(app, email: "tableau@example.com")
            let t = try token(app, for: zak)
            try await backdateAccount(app, zak, to: "2026-11-01T10:00:00Z")
            try await grantConsent(app, token: t)
            #expect(try await weighIn(app, token: t, "2026-11-29", "70").status == .created)
            // Objectif saisi de 2 640 kcal : macros par défaut 99 / 317 / 109
            #expect(try await putGoal(app, token: t, #"{"mode":"manual","manualKcal":2640,"macrosCustom":false}"#).status == .ok)

            // Repas du jour : 756,00 kcal, 62,77 g de protéines, 66,46 g de glucides, 26,05 g de lipides
            try await insertMeal(app, user: zak, "2026-12-02", kcal: "400.00", protein: "30.00", carbs: "40.00", fat: "10.00", type: "breakfast")
            try await insertMeal(app, user: zak, "2026-12-02", kcal: "356.00", protein: "32.77", carbs: "26.46", fat: "16.05")
            // Course et marche saisies : 291 + 98 = 389 kcal (RG40, exemple 1) ; course de 45 min lundi
            _ = try await createActivity(app, token: t, activityBody(ActivityRef.run, at: "2026-12-02T07:00:00Z", minutes: 30, kcal: "291"))
            _ = try await createActivity(app, token: t, activityBody(ActivityRef.briskWalk, at: "2026-12-02T08:00:00Z", minutes: 20, kcal: "98"))
            _ = try await createActivity(app, token: t, activityBody(ActivityRef.run, at: "2026-11-30T07:00:00Z", minutes: 45))
            // Énergie active de 620 kcal, affichée à part
            #expect(try await call(app, .POST, "appios/active-energy-days/import", #"{"days":[{"day":"2026-12-02","kcal":620}]}"#, token: t).status == .ok)
            // 150 minutes de cardio par semaine : 75 faites (45 lundi, 30 aujourd'hui)
            let goal = try await call(app, .POST, "appios/activity-goals",
                                      #"{"metric":"minutes","period":"week","activityCategoryID":"\#(ActivityRef.cardio)","targetValue":150}"#, token: t)
            #expect(goal.status == .created, "\(goal.body.string)")
            let goalID = try goal.content.decode(ActivityGoalResponseDTO.self).id

            let board = try await dashboard(app, token: t)
            #expect(board.date == LocalDate("2026-12-02") && board.generatedAt == Self.now)
            #expect(board.consumed == totals("756.00", "62.77", "66.46", "26.05"))
            #expect(board.mealsCount == 2)
            #expect(board.calorieTarget?.kcalTarget == 2640 && board.calorieTarget?.proteinGTarget == 99
                    && board.calorieTarget?.carbsGTarget == 317 && board.calorieTarget?.fatGTarget == 109)
            #expect(board.calorieTarget?.mode == .manual && board.calorieTarget?.effectiveFrom == LocalDate("2026-12-02"))
            #expect(board.balanceKcal == dec("-1884.00"))
            #expect(board.macros.map { "\($0.macro.rawValue) \($0.consumedG) \($0.targetG) \($0.percent)" }
                    == ["protein 62.77 99 63.4", "carbs 66.46 317 21", "fat 26.05 109 23.9"])
            #expect(board.burned == BurnedSummaryDTO(kcal: dec("389"), sessions: 2, minutes: 50, incomplete: false))
            #expect(board.activeEnergyKcal == dec("620"))
            #expect(board.weekMinutes == 95)
            // 11 h à Paris : aucune alerte de macro, aucune recommandation « il te manque »
            #expect(board.alerts.isEmpty)
            #expect(!board.recommendations.contains { $0.code == .macroMissing })
            #expect(board.activityGoals == [ActivityGoalProgressDTO(
                activityGoalID: goalID, metric: .minutes, period: .week, activityCategoryID: ActivityRef.cardio, targetValue: 150,
                periodStart: LocalDate("2026-11-30")!, periodEnd: LocalDate("2026-12-06")!, achievedValue: 75, percent: 50, reached: false)])
            // 75 minutes de course (la plus pratiquée en cardio), 9,3 MET, 70 kg : (9,3 − 1) × 70 × 75 / 60 = 726,25 kcal
            #expect(board.recommendations == [DashboardRecommendationDTO(
                code: .activitySuggestion, macro: nil, missingG: nil, activityGoalID: goalID, activityTypeID: ActivityRef.run,
                minutes: 75, kcal: dec("726.25"))])
            // Les champs vides sont présents, à null
            let raw = try await call(app, .GET, "appios/dashboard", token: t).body.string
            #expect(raw.contains(#""macro":null"#) && raw.contains(#""missingG":null"#))

            // Une séance non renseignée : incomplete, sans changer la somme (RG31, RG40)
            try await insertActivity(app, user: zak, ActivityRef.yoga, at: "2026-12-02T09:00:00Z", minutes: 10)
            let incomplete = try await dashboard(app, token: t)
            #expect(incomplete.burned == BurnedSummaryDTO(kcal: dec("389"), sessions: 3, minutes: 60, incomplete: true))

            // À 18 h à Paris, les macros sous 80 % donnent une alerte et une recommandation
            app.clock = FixedClock(instant: instant("2026-12-02T17:00:00Z"))
            let evening = try await dashboard(app, token: t)
            #expect(evening.alerts.map { "\($0.code.rawValue) \($0.macro?.rawValue ?? "-") \($0.percent ?? -1)" }
                    == ["macro_low protein 63.4", "macro_low carbs 21", "macro_low fat 23.9"])
            #expect(evening.recommendations.filter { $0.code == .macroMissing }.map { "\($0.macro!.rawValue) \($0.missingG!)" }
                    == ["protein 36.23", "carbs 250.54", "fat 82.95"])
            #expect(evening.recommendations.last?.code == .activitySuggestion)

            // Le même jour vu le lendemain : l'heure d'un jour passé est considérée comme passée
            app.clock = FixedClock(instant: instant("2026-12-03T07:00:00Z"))
            let yesterday = try await dashboard(app, token: t, "?date=2026-12-02")
            #expect(yesterday.alerts.count == 3 && yesterday.date == LocalDate("2026-12-02"))

            // Au-delà de 110 % : alerte à toute heure ; calories dépassées de 116 kcal
            app.clock = FixedClock(instant: Self.now)
            try await insertMeal(app, user: zak, "2026-12-02", kcal: "2000.00", fat: "100.00", type: "dinner")
            let over = try await dashboard(app, token: t)
            #expect(over.alerts == [
                DashboardAlertDTO(code: .calorieGoalExceeded, macro: nil, percent: dec("104.4"), excessKcal: dec("116.00")),
                DashboardAlertDTO(code: .macroHigh, macro: .fat, percent: dec("115.6"), excessKcal: nil)])
            #expect(over.balanceKcal == dec("116.00"))

            // Jour futur : 400 ; date mal formée : 400 ; sans jeton : 401
            #expect(try await call(app, .GET, "appios/dashboard?date=2026-12-03", token: t).status == .badRequest)
            #expect(try await call(app, .GET, "appios/dashboard?date=2026-12-32", token: t).status == .badRequest)
            try await app.testing().test(.GET, "appios/dashboard", afterResponse: { res in
                #expect(res.status == .unauthorized)
            })

            // RG09 : un autre compte ne voit rien de tout cela
            let other = try await makeUser(app, email: "tableau-autre@example.com")
            let empty = try await dashboard(app, token: try token(app, for: other))
            #expect(empty.consumed == .zero && empty.mealsCount == 0 && empty.calorieTarget == nil && empty.balanceKcal == nil)
            #expect(empty.macros.isEmpty && empty.alerts.isEmpty && empty.recommendations.isEmpty && empty.activityGoals.isEmpty)
            #expect(empty.burned == BurnedSummaryDTO(kcal: 0, sessions: 0, minutes: 0, incomplete: false))
            #expect(empty.activeEnergyKcal == nil && empty.weekMinutes == 0)
        }
    }

    @Test("Tableau de bord : progression par jour, par séance et par catégorie ; objectif valable le jour demandé")
    func dashboardGoalProgress() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "progression@example.com")
            let t = try token(app, for: user)
            func post(_ body: String) async throws -> UUID {
                let res = try await call(app, .POST, "appios/activity-goals", body, token: t)
                #expect(res.status == .created, "\(body) \(res.body.string)")
                return try res.content.decode(ActivityGoalResponseDTO.self).id
            }
            app.clock = FixedClock(instant: day(-2))   // lundi 30/11
            let daily = try await post(#"{"metric":"minutes","period":"day","targetValue":40}"#)
            let perSession = try await post(#"{"metric":"kcal","period":"session","activityCategoryID":"\#(ActivityRef.cardio)","targetValue":350}"#)
            let weekly = try await post(#"{"metric":"sessions","period":"week","activityCategoryID":"\#(ActivityRef.walking)","targetValue":2}"#)
            app.clock = FixedClock(instant: Self.now)

            try await insertActivity(app, user: user, ActivityRef.run, at: "2026-12-02T06:00:00Z", minutes: 30, kcal: "300")
            try await insertActivity(app, user: user, ActivityRef.hiit, at: "2026-12-02T07:00:00Z", minutes: 20, kcal: "360.50")
            try await insertActivity(app, user: user, ActivityRef.briskWalk, at: "2026-12-01T07:00:00Z", minutes: 15, kcal: "60")
            try await insertActivity(app, user: user, ActivityRef.briskWalk, at: "2026-12-02T08:00:00Z", minutes: 10)
            // Une séance ignorée ne compte nulle part
            try await insertActivity(app, user: user, ActivityRef.jumpRope, at: "2026-12-02T09:00:00Z", minutes: 60, ignored: true)

            let board = try await dashboard(app, token: t)
            let progress = Dictionary(uniqueKeysWithValues: board.activityGoals.map { ($0.activityGoalID, $0) })
            #expect(progress[daily].map { "\($0.periodStart) \($0.periodEnd) \($0.achievedValue) \($0.percent) \($0.reached)" }
                    == "2026-12-02 2026-12-02 60 150 true")
            // Meilleure séance cardio du jour
            #expect(progress[perSession].map { "\($0.achievedValue) \($0.percent) \($0.reached)" } == "360.5 103 true")
            // Deux marches dans la semaine (lundi 30/11 au dimanche 6/12)
            #expect(progress[weekly].map { "\($0.periodStart) \($0.periodEnd) \($0.achievedValue) \($0.reached)" }
                    == "2026-11-30 2026-12-06 2 true")
            #expect(board.weekMinutes == 75)
            #expect(board.burned == BurnedSummaryDTO(kcal: dec("660.50"), sessions: 3, minutes: 60, incomplete: true))

            // Le 1/12, l'objectif journalier vaut pour ce jour-là ; un objectif né le 2/12 n'y figure pas
            _ = try await post(#"{"metric":"kcal","period":"day","targetValue":100}"#)
            let monday = try await dashboard(app, token: t, "?date=2026-12-01")
            #expect(Set(monday.activityGoals.map(\.activityGoalID)) == [daily, perSession, weekly])
            #expect(monday.activityGoals.first { $0.activityGoalID == daily }?.achievedValue == 15)
            #expect(monday.activityGoals.first { $0.activityGoalID == perSession }?.achievedValue == 0)
        }
    }

    @Test("Suggestion d'activité : la plus pratiquée de la catégorie, à égalité la plus récente, marche rapide sans historique, sans poids")
    func dashboardActivitySuggestion() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "suggestion@example.com")
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            #expect(try await weighIn(app, token: t, "2026-12-01", "70").status == .created)
            func post(_ body: String) async throws -> UUID {
                let res = try await call(app, .POST, "appios/activity-goals", body, token: t)
                #expect(res.status == .created, "\(body) \(res.body.string)")
                return try res.content.decode(ActivityGoalResponseDTO.self).id
            }
            func suggestions() async throws -> [UUID: DashboardRecommendationDTO] {
                let board = try await dashboard(app, token: t)
                return Dictionary(uniqueKeysWithValues: board.recommendations.filter { $0.code == .activitySuggestion }
                    .map { ($0.activityGoalID!, $0) })
            }
            // Sans historique : marche rapide, 200 kcal manquantes → 200 / (3,8 × 70) × 60 = 45,11 → 46 min
            let kcalGoal = try await post(#"{"metric":"kcal","period":"week","targetValue":200}"#)
            let sessionsGoal = try await post(#"{"metric":"sessions","period":"week","targetValue":3}"#)
            let yogaGoal = try await post(#"{"metric":"minutes","period":"week","activityCategoryID":"\#(ActivityRef.yogaCategory)","targetValue":60}"#)
            var found = try await suggestions()
            #expect(found[kcalGoal] == DashboardRecommendationDTO(code: .activitySuggestion, macro: nil, missingG: nil, activityGoalID: kcalGoal,
                                                                   activityTypeID: ActivityRef.briskWalk, minutes: 46, kcal: dec("203.93")))
            // Une séance de 30 minutes sans historique : 3,8 × 70 × 30 / 60 = 133
            #expect(found[sessionsGoal]?.minutes == 30 && found[sessionsGoal]?.kcal == dec("133"))
            // La marche rapide ne compte pas pour un objectif de yoga : pas de suggestion
            #expect(found[yogaGoal] == nil && found.count == 2)

            // Cardio : course 45 et 30 min, HIIT une fois plus récemment ; corde à sauter ignorée trois fois
            let cardioGoal = try await post(#"{"metric":"sessions","period":"week","activityCategoryID":"\#(ActivityRef.cardio)","targetValue":5}"#)
            try await insertActivity(app, user: user, ActivityRef.run, at: "2026-11-20T07:00:00Z", minutes: 45, kcal: "400")
            try await insertActivity(app, user: user, ActivityRef.hiit, at: "2026-11-22T07:00:00Z", minutes: 20, kcal: "300")
            for hour in 1...3 {
                try await insertActivity(app, user: user, ActivityRef.jumpRope, at: "2026-11-23T0\(hour):00:00Z", minutes: 10, ignored: true)
            }
            // Égalité course / HIIT (une séance chacun) : le HIIT, plus récent
            found = try await suggestions()
            #expect(found[cardioGoal]?.activityTypeID == ActivityRef.hiit && found[cardioGoal]?.minutes == 20)
            // Deux courses : la course, durée moyenne (45 + 30) / 2 = 37,5 → 38 min
            try await insertActivity(app, user: user, ActivityRef.run, at: "2026-11-21T07:00:00Z", minutes: 30, kcal: "300")
            found = try await suggestions()
            #expect(found[cardioGoal]?.activityTypeID == ActivityRef.run && found[cardioGoal]?.minutes == 38)
            // La course archivée sort de la suggestion : le HIIT reprend
            try await setArchived(app, ActivityRef.run, true)
            found = try await suggestions()
            #expect(found[cardioGoal]?.activityTypeID == ActivityRef.hiit)
            // L'objectif toutes catégories suit aussi l'historique : HIIT, 11 MET, 200 / (10 × 70) × 60 = 17,14 → 18 min, 210 kcal
            #expect(found[kcalGoal]?.activityTypeID == ActivityRef.hiit && found[kcalGoal]?.minutes == 18 && found[kcalGoal]?.kcal == dec("210"))
            try await setArchived(app, ActivityRef.run, false)

            // Sans poids connu (pas de consentement) : minutes seulement, et rien pour un objectif en kcal
            let other = try await makeUser(app, email: "suggestion-sans-poids@example.com")
            let o = try token(app, for: other)
            let minutesGoal = try await call(app, .POST, "appios/activity-goals", #"{"metric":"minutes","period":"week","targetValue":100}"#, token: o)
                .content.decode(ActivityGoalResponseDTO.self).id
            #expect(try await call(app, .POST, "appios/activity-goals", #"{"metric":"kcal","period":"week","targetValue":100}"#, token: o).status == .created)
            let board = try await dashboard(app, token: o)
            #expect(board.recommendations == [DashboardRecommendationDTO(code: .activitySuggestion, macro: nil, missingG: nil,
                                                                         activityGoalID: minutesGoal, activityTypeID: ActivityRef.briskWalk,
                                                                         minutes: 100, kcal: nil)])
        }
    }

    // MARK: - Historique (RG38, RG52, décision 5)

    @Test("« Dans l'objectif » : de 90 à 110 % de la cible, bornes incluses (2 196 à 2 684 kcal pour 2 440)")
    func historyWithinTargetRule() {
        #expect(HistoryService.isWithinTarget(consumedKcal: dec("2196.00"), targetKcal: 2440))
        #expect(!HistoryService.isWithinTarget(consumedKcal: dec("2195.99"), targetKcal: 2440))
        #expect(HistoryService.isWithinTarget(consumedKcal: dec("2684.00"), targetKcal: 2440))
        #expect(!HistoryService.isWithinTarget(consumedKcal: dec("2684.01"), targetKcal: 2440))
    }

    @Test("Historique par semaine, par jour et par mois : périodes coupées à la plage, cible des jours avec un repas, totaux")
    func historySummaryPeriods() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "historique@example.com")
            let t = try token(app, for: user)
            try await backdateAccount(app, user, to: "2026-11-01T10:00:00Z")
            app.clock = FixedClock(instant: instant("2026-11-10T10:00:00Z"))
            #expect(try await putGoal(app, token: t, #"{"mode":"manual","manualKcal":2440,"macrosCustom":false}"#).status == .ok)
            app.clock = FixedClock(instant: instant("2026-11-20T10:00:00Z"))
            #expect(try await putGoal(app, token: t, #"{"mode":"manual","manualKcal":2640,"macrosCustom":false}"#).status == .ok)
            app.clock = FixedClock(instant: Self.now)

            // Avant la création du compte : pas de cible ; avant la première version : la plus ancienne (2 440)
            try await insertMeal(app, user: user, "2026-10-30", kcal: "1000.00")
            try await insertMeal(app, user: user, "2026-11-03", kcal: "2196.00", protein: "100.00")
            try await insertMeal(app, user: user, "2026-11-12", kcal: "1000.00", type: "breakfast")
            try await insertMeal(app, user: user, "2026-11-12", kcal: "1195.99")
            try await insertMeal(app, user: user, "2026-11-19", kcal: "2684.00")
            try await insertMeal(app, user: user, "2026-11-21", kcal: "2904.01")
            try await insertActivity(app, user: user, ActivityRef.run, at: "2026-11-21T08:00:00Z", minutes: 30, kcal: "291")
            try await insertActivity(app, user: user, ActivityRef.yoga, at: "2026-11-23T08:00:00Z", minutes: 20)
            try await insertActivity(app, user: user, ActivityRef.run, at: "2026-11-05T08:00:00Z", minutes: 50, ignored: true)

            let weeks = try await historySummary(app, token: t, "?from=2026-10-28&to=2026-11-24&groupBy=week")
            #expect(weeks.from == LocalDate("2026-10-28") && weeks.to == LocalDate("2026-11-24") && weeks.groupBy == .week)
            #expect(weeks.periods.map { "\($0.periodStart!) \($0.periodEnd!)" } == [
                "2026-10-28 2026-11-01", "2026-11-02 2026-11-08", "2026-11-09 2026-11-15", "2026-11-16 2026-11-22", "2026-11-23 2026-11-24"])
            #expect(weeks.periods.map { "\($0.consumed.kcal) \($0.mealsCount) \($0.daysLogged) \($0.targetKcal.map(String.init) ?? "null") \($0.daysWithTarget)" } == [
                "1000 1 1 null 0", "2196 1 1 2440 1", "2195.99 2 1 2440 1", "5588.01 2 2 5080 2", "0 0 0 null 0"])
            #expect(weeks.periods.map { "\($0.burnedKcal) \($0.burnedIncomplete) \($0.sessions) \($0.activityMinutes)" } == [
                "0 false 0 0", "0 false 0 0", "0 false 0 0", "291 false 1 30", "0 true 1 20"])
            #expect(weeks.periods[1].consumed.proteinG == 100)
            #expect(weeks.totals == HistoryPeriodSummaryDTO(
                periodStart: nil, periodEnd: nil, consumed: totals("10980.00", "100", "0", "0"), burnedKcal: dec("291"),
                burnedIncomplete: true, sessions: 2, activityMinutes: 50, mealsCount: 6, daysLogged: 5, targetKcal: 9960, daysWithTarget: 4))
            let raw = try await call(app, .GET, "appios/history?from=2026-10-28&to=2026-11-24&groupBy=week", token: t).body.string
            #expect(raw.contains(#""targetKcal":null"#))
            // Les totaux n'ont pas de bornes de période
            let object = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]
            let totalsKeys = Set((object?["totals"] as? [String: Any])?.keys.map { $0 } ?? [])
            #expect(!totalsKeys.contains("periodStart") && !totalsKeys.contains("periodEnd") && totalsKeys.contains("targetKcal"))

            // Par jour : chaque jour, même vide ; « dans l'objectif » se lit sur chaque jour
            let days = try await historySummary(app, token: t, "?from=2026-11-19&to=2026-11-21&groupBy=day")
            #expect(days.periods.map { "\($0.periodStart!) \($0.consumed.kcal) \($0.targetKcal.map(String.init) ?? "null")" }
                    == ["2026-11-19 2684 2440", "2026-11-20 0 null", "2026-11-21 2904.01 2640"])
            #expect(HistoryService.isWithinTarget(consumedKcal: days.periods[0].consumed.kcal, targetKcal: days.periods[0].targetKcal!))
            #expect(!HistoryService.isWithinTarget(consumedKcal: days.periods[2].consumed.kcal, targetKcal: days.periods[2].targetKcal!))

            // Par mois, avec une fin dans le futur (acceptée, jours futurs vides)
            let months = try await historySummary(app, token: t, "?from=2026-10-28&to=2026-12-10&groupBy=month")
            #expect(months.periods.map { "\($0.periodStart!) \($0.periodEnd!) \($0.mealsCount)" }
                    == ["2026-10-28 2026-10-31 1", "2026-11-01 2026-11-30 5", "2026-12-01 2026-12-10 0"])
            // Fin d'année : décembre puis janvier
            let yearEnd = try await historySummary(app, token: t, "?from=2025-12-15&to=2026-01-02&groupBy=month")
            #expect(yearEnd.periods.map { "\($0.periodStart!) \($0.periodEnd!)" } == ["2025-12-15 2025-12-31", "2026-01-01 2026-01-02"])

            // Plage obligatoire, dans l'ordre, 366 jours au plus ; groupBy obligatoire
            #expect(try await historySummary(app, token: t, "?from=2025-12-02&to=2026-12-02&groupBy=week").periods.count == 53)
            for bad in ["?to=2026-11-24&groupBy=day", "?from=2026-11-24&groupBy=day", "?from=2026-11-24&to=2026-11-23&groupBy=day",
                        "?from=2025-12-01&to=2026-12-02&groupBy=day", "?from=2026-11-01&to=2026-11-24",
                        "?from=2026-11-01&to=2026-11-24&groupBy=year", "?from=2026-11-31&to=2026-12-01&groupBy=day"] {
                #expect(try await call(app, .GET, "appios/history\(bad)", token: t).status == .badRequest, "\(bad)")
            }

            // RG09 : un autre compte ne voit que ses propres données, vides
            let other = try await makeUser(app, email: "historique-autre@example.com")
            let empty = try await historySummary(app, token: try token(app, for: other), "?from=2026-10-28&to=2026-11-24&groupBy=week")
            #expect(empty.totals == HistoryPeriodSummaryDTO(periodStart: nil, periodEnd: nil, consumed: .zero, burnedKcal: 0,
                                                            burnedIncomplete: false, sessions: 0, activityMinutes: 0, mealsCount: 0,
                                                            daysLogged: 0, targetKcal: nil, daysWithTarget: 0))
        }
    }

    @Test("Détail d'un jour : repas, séances, kcal brûlées, cible du jour ; pesée et énergie active seulement avec consentement ; RG09")
    func historyDayDetail() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "jour@example.com")
            let t = try token(app, for: user)
            try await backdateAccount(app, user, to: "2026-11-01T10:00:00Z")
            app.clock = FixedClock(instant: instant("2026-11-20T10:00:00Z"))
            #expect(try await putGoal(app, token: t, #"{"mode":"manual","manualKcal":2640,"macrosCustom":false}"#).status == .ok)
            app.clock = FixedClock(instant: Self.now)
            try await insertMeal(app, user: user, "2026-11-21", kcal: "500.00", protein: "20.00", type: "breakfast")
            try await insertMeal(app, user: user, "2026-11-21", kcal: "900.50", carbs: "80.00", type: "dinner")
            try await insertActivity(app, user: user, ActivityRef.run, at: "2026-11-21T08:00:00Z", minutes: 30, kcal: "291")
            try await insertActivity(app, user: user, ActivityRef.yoga, at: "2026-11-21T18:00:00Z", minutes: 20)
            // Pesée présente en base, mais pas de consentement actif : pas renvoyée
            try await addWeighIn(app, user: user, day: "2026-11-21", kg: "80.00")

            var detail = try await historyDay(app, token: t, "2026-11-21")
            #expect(detail.date == LocalDate("2026-11-21"))
            #expect(detail.meals.map(\.mealType) == [.breakfast, .dinner])
            #expect(detail.consumed == totals("1400.50", "20.00", "80.00", "0"))
            #expect(detail.activities.map(\.activityTypeID) == [ActivityRef.run, ActivityRef.yoga])
            #expect(detail.burned == BurnedSummaryDTO(kcal: dec("291"), sessions: 2, minutes: 50, incomplete: true))
            #expect(detail.calorieTarget?.kcalTarget == 2640 && detail.calorieTarget?.effectiveFrom == LocalDate("2026-11-20"))
            #expect(detail.weighIn == nil && detail.activeEnergyKcal == nil)
            let raw = try await call(app, .GET, "appios/history/days/2026-11-21", token: t).body.string
            #expect(raw.contains(#""weighIn":null"#) && raw.contains(#""activeEnergyKcal":null"#))

            // Avec un consentement actif : la pesée et l'énergie active du jour
            try await grantConsent(app, token: t)
            #expect(try await call(app, .POST, "appios/active-energy-days/import", #"{"days":[{"day":"2026-11-21","kcal":620}]}"#, token: t).status == .ok)
            detail = try await historyDay(app, token: t, "2026-11-21")
            #expect(detail.weighIn?.weightKg == dec("80") && detail.weighIn?.weighedOn == LocalDate("2026-11-21"))
            #expect(detail.activeEnergyKcal == dec("620"))

            // Jour sans rien, avant la création du compte : pas de cible
            let before = try await historyDay(app, token: t, "2026-10-15")
            #expect(before.meals.isEmpty && before.activities.isEmpty && before.calorieTarget == nil && before.consumed == .zero)
            // Jour futur ou mal formé : 400
            #expect(try await call(app, .GET, "appios/history/days/2026-12-03", token: t).status == .badRequest)
            #expect(try await call(app, .GET, "appios/history/days/2026-02-30", token: t).status == .badRequest)

            // RG09 : le même jour lu par un autre compte ne montre aucune donnée du premier
            let other = try await makeUser(app, email: "jour-autre@example.com")
            let o = try token(app, for: other)
            try await grantConsent(app, token: o)
            let foreign = try await historyDay(app, token: o, "2026-11-21")
            #expect(foreign.meals.isEmpty && foreign.activities.isEmpty && foreign.consumed == .zero)
            #expect(foreign.weighIn == nil && foreign.activeEnergyKcal == nil && foreign.calorieTarget == nil)
            #expect(foreign.burned == BurnedSummaryDTO(kcal: 0, sessions: 0, minutes: 0, incomplete: false))
        }
    }
}
