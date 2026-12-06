import Fluent
import Foundation
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests du lot A, objectif calorique (contrat memoire-claude/a-faire/contrat-objectifs-admin-2026-12-04.md).
// Ils font partie de la suite « Socle avec base de test ».
extension ZakFitAPITests {
    /// Profil de Zak dans la démo : homme, né en 1994, 180 cm, modérément actif, perte
    static let zakProfile = #"{"birthYear":1994,"sex":"male","heightCm":180,"activityLevel":"moderate","goalOrientation":"lose"}"#

    /// Instant à `days` jours de l'horloge des tests (même heure, 10 h UTC)
    func day(_ days: Int) -> Date { Self.now.addingTimeInterval(Double(days) * 86_400) }

    func weighIn(_ app: Application, token t: String, _ day: String, _ kg: String, extra: String = "") async throws -> TestingHTTPResponse {
        try await call(app, .POST, "appios/weigh-ins", #"{"weighedOn":"\#(day)","weightKg":\#(kg)\#(extra)}"#, token: t)
    }

    func putGoal(_ app: Application, token t: String, _ body: String) async throws -> TestingHTTPResponse {
        try await call(app, .PUT, "appios/calorie-goal", body, token: t)
    }

    func goalHistory(_ app: Application, token t: String, _ query: String = "") async throws -> [CalorieTargetVersionDTO] {
        let res = try await call(app, .GET, "appios/calorie-goal/history\(query)", token: t)
        #expect(res.status == .ok, "\(query) \(res.body.string)")
        return try res.content.decode([CalorieTargetVersionDTO].self)
    }

    static let computedBody = #"{"mode":"computed","manualKcal":null,"macrosCustom":false}"#

    // MARK: - Objectif calculé et versions (RG34, RG52)

    @Test("Objectif calculé de Zak : 2 440 puis 2 430, pas de version à 85,90 kg, pesée d'hier versionnée aujourd'hui, une version par jour")
    func computedGoalVersions() async throws {
        try await withAuthApp { app in
            let zak = try await makeUser(app, email: "zak@example.com")
            let t = try token(app, for: zak)
            app.clock = FixedClock(instant: day(-4))   // samedi 28/11
            try await grantProfile(app, token: t, Self.zakProfile)
            #expect(try await weighIn(app, token: t, "2026-11-28", "86.40").status == .created)
            let created = try await putGoal(app, token: t, Self.computedBody)
            #expect(created.status == .ok, "\(created.body.string)")
            let goal = try created.content.decode(CalorieGoalResponseDTO.self)
            #expect(goal.mode == .computed && goal.manualKcal == nil && goal.effectiveKcal == 2440)
            #expect(goal.computation == .init(restingKcal: 1834, pal: dec("1.6"), totalKcal: 2934, orientationAdjustmentKcal: -500,
                                              floorApplied: false, ceilingApplied: false))
            #expect(goal.proteinGTarget == 92 && goal.carbsGTarget == 293 && goal.fatGTarget == 100 && !goal.macrosCustom)
            #expect(goal.warnings.isEmpty)
            #expect(created.body.string.contains(#""manualKcal":null"#))
            #expect(try await goalHistory(app, token: t).map { "\($0.effectiveFrom) \($0.kcalTarget) \($0.proteinGTarget)/\($0.carbsGTarget)/\($0.fatGTarget) \($0.mode)" }
                    == ["2026-11-28 2440 92/293/100 computed"])

            app.clock = FixedClock(instant: day(-3))
            #expect(try await weighIn(app, token: t, "2026-11-29", "86.10").status == .created)
            app.clock = FixedClock(instant: day(-2))
            // 85,90 kg : la cible reste 2 430, aucune nouvelle version
            #expect(try await weighIn(app, token: t, "2026-11-30", "85.90").status == .created)
            var history = try await goalHistory(app, token: t)
            #expect(history.map(\.effectiveFrom.description) == ["2026-11-29", "2026-11-28"])
            #expect(history.first?.kcalTarget == 2430 && history.first?.proteinGTarget == 91 && history.first?.fatGTarget == 100)
            #expect(try await call(app, .GET, "appios/calorie-goal", token: t).content.decode(CalorieGoalResponseDTO.self).effectiveKcal == 2430)

            // Mercredi 2/12 : une pesée datée d'hier crée une version datée d'aujourd'hui (décision du 04/12)
            app.clock = FixedClock(instant: Self.now)
            #expect(try await weighIn(app, token: t, "2026-12-01", "85.50").status == .created)
            history = try await goalHistory(app, token: t)
            #expect(history.map(\.effectiveFrom.description) == ["2026-12-02", "2026-11-29", "2026-11-28"])
            #expect(history.first?.kcalTarget == 2420 && history.first?.carbsGTarget == 290 && history.first?.fatGTarget == 99)

            // Deuxième changement le même jour (profil de santé) : la version du jour est remplacée
            #expect(try await call(app, .PATCH, "appios/health-profile", #"{"goalOrientation":"maintain"}"#, token: t).status == .ok)
            history = try await goalHistory(app, token: t)
            // 85,50 kg : REE 1 825 × 1,6 = 2 920
            #expect(history.count == 3 && history.first?.effectiveFrom.description == "2026-12-02" && history.first?.kcalTarget == 2920)
            let stored = try await (app.db as! any SQLDatabase).raw("""
                SELECT protein_g_target AS p FROM calorie_goal WHERE id_user = \(bind: try zak.requireID())
                """).first()?.decode(column: "p", as: Int.self)
            #expect(stored == EnergyCalculator.defaultMacros(kcal: 2920).protein)

            // Import d'une pesée plus ancienne que la dernière : le poids courant ne change pas, pas de recalcul
            let older = try await call(app, .POST, "appios/weigh-ins/import",
                                       #"{"weighIns":[{"healthUUID":"\#(UUID())","weighedOn":"2026-11-01","weightKg":90}]}"#, token: t)
            #expect(try older.content.decode(WeighInImportResultDTO.self).imported == 1)
            #expect(try await goalHistory(app, token: t).first?.kcalTarget == 2920)
            // Import de la pesée du jour : nouvelle cible, toujours une seule version aujourd'hui
            let newer = try await call(app, .POST, "appios/weigh-ins/import",
                                       #"{"weighIns":[{"healthUUID":"\#(UUID())","weighedOn":"2026-12-02","weightKg":83.9}]}"#, token: t)
            #expect(try newer.content.decode(WeighInImportResultDTO.self).imported == 1)
            history = try await goalHistory(app, token: t)
            // 83,90 kg : REE 1 809 × 1,6 = 2 894,4 → 2 900
            #expect(history.count == 3 && history.first?.kcalTarget == 2900)
        }
    }

    @Test("Mode calculé devenu impossible à calculer : la cible reste la dernière version, sans nouvelle version")
    func computedGoalWithoutData() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "sans-pesee@example.com")
            let t = try token(app, for: user)
            app.clock = FixedClock(instant: day(-2))
            try await grantProfile(app, token: t, Self.zakProfile)
            let weighed = try await weighIn(app, token: t, "2026-11-30", "86.40").content.decode(WeighInResponseDTO.self)
            #expect(try await putGoal(app, token: t, Self.computedBody).status == .ok)

            app.clock = FixedClock(instant: Self.now)
            // Suppression de la seule pesée : 204, cible et versions inchangées, plus de détail du calcul
            #expect(try await call(app, .DELETE, "appios/weigh-ins/\(weighed.id)", token: t).status == .noContent)
            var goal = try await call(app, .GET, "appios/calorie-goal", token: t).content.decode(CalorieGoalResponseDTO.self)
            #expect(goal.mode == .computed && goal.effectiveKcal == 2440 && goal.computation == nil)
            #expect(goal.proteinGTarget == 92)
            #expect(try await goalHistory(app, token: t).map(\.effectiveFrom.description) == ["2026-11-30"])
            // Un champ du profil vidé : rien ne change non plus
            #expect(try await call(app, .PATCH, "appios/health-profile", #"{"heightCm":null}"#, token: t).status == .ok)
            #expect(try await goalHistory(app, token: t).count == 1)
            // Le calcul reprend à la prochaine donnée complète
            #expect(try await call(app, .PATCH, "appios/health-profile", #"{"heightCm":180}"#, token: t).status == .ok)
            #expect(try await weighIn(app, token: t, "2026-12-02", "85.50").status == .created)
            goal = try await call(app, .GET, "appios/calorie-goal", token: t).content.decode(CalorieGoalResponseDTO.self)
            #expect(goal.effectiveKcal == 2420 && goal.computation?.restingKcal == 1825)
            #expect(try await goalHistory(app, token: t).map(\.effectiveFrom.description) == ["2026-12-02", "2026-11-30"])
            // En mode calculé, PUT sans pesée répond 409
            let today = try await call(app, .GET, "appios/weigh-ins", token: t).content.decode([WeighInResponseDTO].self)
            for weighIn in today {
                #expect(try await call(app, .DELETE, "appios/weigh-ins/\(weighIn.id)", token: t).status == .noContent)
            }
            let noWeight = try await putGoal(app, token: t, Self.computedBody)
            #expect(noWeight.status == .conflict && reason(noWeight) == GoalsError.noWeighIn.reason)
        }
    }

    // MARK: - Objectif saisi, macros et avertissements (RG35, RG36, RG12)

    @Test("Objectif saisi : 1 199 et 6 001 refusés, avertissements sous la REE, macros personnalisées, corps invalides")
    func manualGoal() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "saisi@example.com")
            let t = try token(app, for: user)
            try await grantProfile(app, token: t, Self.zakProfile)
            #expect(try await weighIn(app, token: t, "2026-12-01", "86.40").status == .created)
            func manual(_ kcal: String, macros: String = #","macrosCustom":false"#) -> String {
                #"{"mode":"manual","manualKcal":\#(kcal)\#(macros)}"#
            }
            for kcal in ["1199", "6001"] {
                let res = try await putGoal(app, token: t, manual(kcal))
                #expect(res.status == .badRequest && reason(res) == GoalsError.invalidManualKcal.reason, "\(kcal)")
            }
            // Aucun objectif n'a été créé par les refus
            #expect(try await call(app, .GET, "appios/calorie-goal", token: t).status == .notFound)

            let expected: [(String, [CalorieGoalWarning])] = [
                ("1200", [.belowRestingEnergy]), ("6000", []), ("1800", [.belowRestingEnergy]), ("1834", []),
            ]
            for (kcal, warnings) in expected {
                let res = try await putGoal(app, token: t, manual(kcal))
                #expect(res.status == .ok, "\(kcal) \(res.body.string)")
                let goal = try res.content.decode(CalorieGoalResponseDTO.self)
                #expect(goal.mode == .manual && goal.manualKcal == Int(kcal) && goal.effectiveKcal == Int(kcal))
                #expect(goal.computation == nil && goal.warnings == warnings, "\(kcal)")
                #expect(res.body.string.contains(#""computation":null"#))
            }
            // Macros proposées recalculées avec la cible : 1 834 kcal → 69 / 220 / 75
            var goal = try await call(app, .GET, "appios/calorie-goal", token: t).content.decode(CalorieGoalResponseDTO.self)
            #expect(goal.proteinGTarget == 69 && goal.carbsGTarget == 220 && goal.fatGTarget == 75)
            // Tous les changements le même jour : une seule version, la dernière
            var history = try await goalHistory(app, token: t)
            #expect(history.count == 1 && history.first?.kcalTarget == 1834 && history.first?.mode == .manual)

            // Exemple de l'OpenAPI : 2 400 kcal, 140/260/85 → hors ANSES, sans écart de 10 %
            let custom = try await putGoal(app, token: t, manual("2400", macros: #","macrosCustom":true,"proteinGTarget":140,"carbsGTarget":260,"fatGTarget":85"#))
            goal = try custom.content.decode(CalorieGoalResponseDTO.self)
            #expect(goal.macrosCustom && goal.proteinGTarget == 140 && goal.carbsGTarget == 260 && goal.fatGTarget == 85)
            #expect(goal.warnings == [.macrosOutsideANSES])
            let mismatch = try await putGoal(app, token: t, manual("2400", macros: #","macrosCustom":true,"proteinGTarget":75,"carbsGTarget":240,"fatGTarget":82"#))
            // 4 × 75 + 4 × 240 + 9 × 82 = 1 998 kcal : écart de 402 > 240, répartition dans les intervalles
            #expect(try mismatch.content.decode(CalorieGoalResponseDTO.self).warnings == [.macrosEnergyMismatch])

            // Corps contraires au schéma : 400 avec un message en français
            let invalid: [(String, GoalsError)] = [
                (#"{"mode":"manual","macrosCustom":false}"#, .manualKcalRequired),
                (#"{"mode":"manual","manualKcal":null,"macrosCustom":false}"#, .manualKcalRequired),
                (#"{"mode":"computed","manualKcal":2000,"macrosCustom":false}"#, .manualKcalWithComputed),
                (manual("2000", macros: #","macrosCustom":true,"proteinGTarget":100,"carbsGTarget":200"#), .macrosRequired),
                (manual("2000", macros: #","macrosCustom":true,"proteinGTarget":100,"carbsGTarget":1001,"fatGTarget":70"#), .invalidMacro),
                (manual("2000", macros: #","macrosCustom":true,"proteinGTarget":-1,"carbsGTarget":100,"fatGTarget":70"#), .invalidMacro),
            ]
            for (body, error) in invalid {
                let res = try await putGoal(app, token: t, body)
                #expect(res.status == .badRequest && reason(res) == error.reason, "\(body)")
            }
            #expect(try await putGoal(app, token: t, #"{"mode":"auto","macrosCustom":false}"#).status == .badRequest)

            // En mode saisi, une nouvelle pesée ne change ni la cible ni les versions
            history = try await goalHistory(app, token: t)
            #expect(try await weighIn(app, token: t, "2026-12-02", "80").status == .created)
            #expect(try await goalHistory(app, token: t) == history)

            // Passage en mode calculé, macros personnalisées gardées (RG36) ; puis retour au même objectif saisi
            let computed = try await putGoal(app, token: t, #"{"mode":"computed","macrosCustom":true,"proteinGTarget":75,"carbsGTarget":240,"fatGTarget":82}"#)
            goal = try computed.content.decode(CalorieGoalResponseDTO.self)
            // 80 kg : REE 1 770 × 1,6 − 500 = 2 332 → 2 340
            #expect(goal.mode == .computed && goal.effectiveKcal == 2340 && goal.proteinGTarget == 75)
            #expect(goal.warnings == [.macrosEnergyMismatch])
            #expect(try await weighIn(app, token: t, "2026-12-02", "86.40", extra: #","replaceExisting":true"#).status == .ok)
            goal = try await call(app, .GET, "appios/calorie-goal", token: t).content.decode(CalorieGoalResponseDTO.self)
            #expect(goal.effectiveKcal == 2440 && goal.proteinGTarget == 75 && goal.carbsGTarget == 240 && goal.fatGTarget == 82)
        }
    }

    @Test("Planchers et plafond par l'API, avertissement d'âge 19-78, recalcul après le profil de santé")
    func goalFloorsThroughAPI() async throws {
        try await withAuthApp { app in
            let cases: [(String, String, String, Int, Bool, Bool)] = [
                ("plancher-ree", #"{"birthYear":1996,"sex":"female","heightCm":160,"activityLevel":"low","goalOrientation":"lose"}"#, "55", 1240, true, false),
                ("plancher-fixe", #"{"birthYear":1966,"sex":"female","heightCm":152,"activityLevel":"low","goalOrientation":"lose"}"#, "45", 1200, true, false),
                ("plafond", #"{"birthYear":2007,"sex":"male","heightCm":250,"activityLevel":"very_active","goalOrientation":"gain"}"#, "300", 6000, false, true),
            ]
            for (name, profile, kg, target, floor, ceiling) in cases {
                let t = try token(app, for: try await makeUser(app, email: "\(name)@example.com"))
                try await grantProfile(app, token: t, profile)
                #expect(try await weighIn(app, token: t, "2026-12-02", kg).status == .created)
                let goal = try await putGoal(app, token: t, Self.computedBody).content.decode(CalorieGoalResponseDTO.self)
                #expect(goal.effectiveKcal == target && goal.computation?.floorApplied == floor && goal.computation?.ceilingApplied == ceiling, "\(name)")
                // 60 ans et 19 ans sont dans la plage de Mifflin-St Jeor (19 à 78 ans)
                #expect(goal.warnings.isEmpty, "\(name)")
            }
            // 80 ans : hors de la plage, avertissement sans refus ; le PATCH du profil recalcule la cible
            let t = try token(app, for: try #require(try await User.query(on: app.db).filter(\.$email == "plancher-fixe@example.com").first()))
            #expect(try await call(app, .PATCH, "appios/health-profile", #"{"birthYear":1946}"#, token: t).status == .ok)
            let goal = try await call(app, .GET, "appios/calorie-goal", token: t).content.decode(CalorieGoalResponseDTO.self)
            #expect(goal.warnings == [.ageOutsideFormulaRange] && goal.effectiveKcal == 1200)
            #expect(goal.computation?.restingKcal == 839)
        }
    }

    // MARK: - Consentement et absence d'objectif

    @Test("Sans consentement : pesées, énergie active et mode calculé répondent 409 ; sans objectif, GET 404 et historique vide")
    func goalAndHealthDataNeedConsent() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "sans-consentement@example.com"))
            let notFound = try await call(app, .GET, "appios/calorie-goal", token: t)
            #expect(notFound.status == .notFound && reason(notFound) == GoalsError.notFound.reason)
            #expect(try await goalHistory(app, token: t).isEmpty)
            #expect(try await call(app, .GET, "appios/calorie-goal/history?from=2026-12-02&to=2026-12-01", token: t).status == .badRequest)

            let requests: [(HTTPMethod, String, String?)] = [
                (.PUT, "appios/calorie-goal", Self.computedBody),
                (.GET, "appios/weigh-ins", nil),
                (.POST, "appios/weigh-ins", #"{"weighedOn":"2026-12-02","weightKg":70}"#),
                (.POST, "appios/weigh-ins/import", #"{"weighIns":[{"healthUUID":"\#(UUID())","weighedOn":"2026-12-02","weightKg":70}]}"#),
                (.GET, "appios/active-energy-days", nil),
                (.POST, "appios/active-energy-days/import", #"{"days":[{"day":"2026-12-02","kcal":300}]}"#),
            ]
            for (method, path, body) in requests {
                let res = try await call(app, method, path, body, token: t)
                #expect(res.status == .conflict && reason(res) == HealthError.consentRequired.reason, "\(method) \(path)")
            }
            // Le mode saisi ne demande pas de consentement : aucun avertissement tiré de la santé
            let manual = try await putGoal(app, token: t, #"{"mode":"manual","manualKcal":1500,"macrosCustom":false}"#)
            #expect(manual.status == .ok)
            #expect(try manual.content.decode(CalorieGoalResponseDTO.self).warnings.isEmpty)

            // Consentement donné, profil incomplet, puis sans pesée : 409 avec la bonne raison
            #expect(try await call(app, .POST, "appios/health-consents", #"{"textVersion":"2026-11-v1","accepted":true}"#, token: t).status == .created)
            let incomplete = try await putGoal(app, token: t, Self.computedBody)
            #expect(incomplete.status == .conflict && reason(incomplete) == GoalsError.incompleteProfile.reason)
            #expect(try await call(app, .PATCH, "appios/health-profile", Self.zakProfile, token: t).status == .ok)
            let noWeight = try await putGoal(app, token: t, Self.computedBody)
            #expect(noWeight.status == .conflict && reason(noWeight) == GoalsError.noWeighIn.reason)
            // L'échec n'a rien changé : toujours le mode saisi
            #expect(try await call(app, .GET, "appios/calorie-goal", token: t).content.decode(CalorieGoalResponseDTO.self).mode == .manual)
        }
    }

    // MARK: - Changement de mode (amendement C4)

    @Test("Amendement C4 : un changement de mode à cible égale crée ou met à jour la version du jour, dans les deux sens")
    func modeChangeAtSameTargetRecordsVersion() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "mode-c4@example.com")
            let userID = try user.requireID()
            let t = try token(app, for: user)
            func versions() async throws -> [String] {
                try await goalHistory(app, token: t).map { "\($0.effectiveFrom) \($0.kcalTarget) \($0.mode)" }
            }
            func calculated() async throws {
                try await grantConsent(app, token: t)
                #expect(try await call(app, .PATCH, "appios/health-profile", Self.zakProfile, token: t).status == .ok)
                #expect(try await weighIn(app, token: t, "2026-11-30", "86.40").status == .created)
                #expect(try await putGoal(app, token: t, Self.computedBody).status == .ok)
            }
            try await calculated()
            #expect(try await versions() == ["2026-12-02 2440 computed"])

            // Retrait : l'objectif passe en mode saisi, 2 440, et la version du jour aussi (RG11)
            #expect(try await call(app, .PATCH, "appios/health-consents/withdraw", nil, token: t).status == .ok)
            #expect(try await versions() == ["2026-12-02 2440 manual"])

            // (a) Nouveau consentement, puis PUT computed à la même cible : la version du jour repasse en calculé
            try await calculated()
            #expect(try await versions() == ["2026-12-02 2440 computed"])

            // (b) PUT manual à la même cible : la version du jour passe en saisi, et survit au retrait
            #expect(try await putGoal(app, token: t, #"{"mode":"manual","manualKcal":2440,"macrosCustom":false}"#).status == .ok)
            #expect(try await versions() == ["2026-12-02 2440 manual"])
            #expect(try await call(app, .PATCH, "appios/health-consents/withdraw", nil, token: t).status == .ok)
            #expect(try await versions() == ["2026-12-02 2440 manual"])
            #expect(try await dashboard(app, token: t).calorieTarget?.kcalTarget == 2440)

            // Un jour plus tard, un changement de mode à cible égale crée une nouvelle version, datée du jour
            app.clock = FixedClock(instant: day(1))
            try await calculated()
            #expect(try await versions() == ["2026-12-03 2440 computed", "2026-12-02 2440 manual"])
            #expect(try await count(app, """
                SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g USING (id_calorie_goal)
                WHERE g.id_user = \(bind: userID)
                """) == 2)
        }
    }

    // MARK: - Historique et cible d'un jour (RG52, décisions du 02/12 et du 04/12)

    @Test("Historique filtré par plage ; cible d'un jour avec repli sur la plus ancienne version, null avant la création du compte")
    func targetOfADay() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            let user = try await makeUser(app, email: "versions@example.com")
            let userID = try user.requireID()
            // Compte créé le 1er novembre à 23 h 30 UTC : déjà le 2 novembre à Paris
            let created = Date(timeIntervalSince1970: 1_793_575_800)
            try await sql.raw("UPDATE `user` SET created_at = \(bind: created) WHERE id_user = \(bind: userID)").run()
            let user2 = try #require(try await User.find(userID, on: app.db))
            #expect(GoalService.accountStart(user2).description == "2026-11-02")
            let goalID = UUID()
            try await sql.raw("""
                INSERT INTO calorie_goal (id_calorie_goal, mode, manual_kcal, protein_g_target, carbs_g_target, fat_g_target, updated_at, id_user)
                VALUES (\(bind: goalID), 'manual', 2400, 90, 288, 99, \(bind: Self.now), \(bind: userID))
                """).run()
            for (day, kcal) in [("2026-11-10", 2000), ("2026-11-20", 2200), ("2026-11-25", 2400)] {
                try await sql.raw("""
                    INSERT INTO calorie_target_history (id_calorie_target_history, effective_from, kcal_target, protein_g_target, carbs_g_target, fat_g_target, mode, id_calorie_goal)
                    VALUES (\(bind: UUID()), \(bind: LocalDate(day)!), \(bind: kcal), 90, 288, 99, 'manual', \(bind: goalID))
                    """).run()
            }
            let t = try token(app, for: user2)
            func days(_ query: String) async throws -> [String] {
                try await goalHistory(app, token: t, query).map(\.effectiveFrom.description)
            }
            #expect(try await days("") == ["2026-11-25", "2026-11-20", "2026-11-10"])
            // La version qui court au premier jour de la plage est comprise
            #expect(try await days("?from=2026-11-21&to=2026-11-30") == ["2026-11-25", "2026-11-20"])
            #expect(try await days("?from=2026-11-26") == ["2026-11-25"])
            #expect(try await days("?to=2026-11-15") == ["2026-11-10"])
            // Décision 4 (M5) : une plage antérieure à toute version prend la plus ancienne, à partir du 2/11 seulement
            #expect(try await days("?from=2026-11-01&to=2026-11-09") == ["2026-11-10"])
            #expect(try await days("?from=2026-11-05&to=2026-11-08") == ["2026-11-10"])
            #expect(try await days("?to=2026-11-02") == ["2026-11-10"])
            #expect(try await days("?to=2026-11-01").isEmpty)
            #expect(try await days("?from=2026-10-01&to=2026-11-01").isEmpty)
            #expect(try await call(app, .GET, "appios/calorie-goal/history?from=2026-11-10&to=2026-11-09", token: t).status == .badRequest)
            #expect(try await call(app, .GET, "appios/calorie-goal/history?from=hier", token: t).status == .badRequest)

            // Cible d'un jour, en Swift et en SQL : même règle
            let expected: [(String, Int?)] = [
                ("2026-11-01", nil), ("2026-11-02", 2000), ("2026-11-09", 2000), ("2026-11-10", 2000),
                ("2026-11-19", 2000), ("2026-11-20", 2200), ("2026-11-24", 2200), ("2026-11-25", 2400), ("2026-12-02", 2400),
            ]
            let start = GoalService.accountStart(user2)
            for (text, kcal) in expected {
                let day = try #require(LocalDate(text))
                #expect(try await GoalService.target(for: user2, on: day, on: app.db)?.kcalTarget == kcal, "\(text)")
                let subquery = GoalService.targetSQL(.kcal, goalID: "g.id_calorie_goal", day: "\(bind: day)", accountStart: "\(bind: start)")
                let row = try await sql.raw("SELECT \(subquery) AS k FROM calorie_goal g WHERE g.id_user = \(bind: userID)").first()
                #expect(try row?.decode(column: "k", as: Int?.self) == kcal, "SQL \(text)")
            }
            // Un autre compte n'a pas de cible, même avec les mêmes jours (RG09)
            let other = try await makeUser(app, email: "autre-versions@example.com")
            #expect(try await GoalService.target(for: other, on: LocalDate("2026-12-02")!, on: app.db) == nil)
            #expect(try await goalHistory(app, token: try token(app, for: other)).isEmpty)
        }
    }
}
