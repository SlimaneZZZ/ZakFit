import Fluent
import Foundation
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests du lot C, objectifs d'activité et rappels (contrat memoire-claude/a-faire/contrat-objectifs-admin-2026-12-04.md).
// Ils font partie de la suite « Socle avec base de test ». L'horloge des tests vaut le mercredi 2/12/2026.
extension ZakFitAPITests {
    func activityGoals(_ app: Application, token t: String, _ query: String = "") async throws -> [ActivityGoalResponseDTO] {
        let res = try await call(app, .GET, "appios/activity-goals\(query)", token: t)
        #expect(res.status == .ok, "\(query) \(res.body.string)")
        return try res.content.decode([ActivityGoalResponseDTO].self)
    }

    func reminderSettings(_ app: Application, token t: String) async throws -> [ReminderSettingResponseDTO] {
        let res = try await call(app, .GET, "appios/reminder-settings", token: t)
        #expect(res.status == .ok, "\(res.body.string)")
        return try res.content.decode([ReminderSettingResponseDTO].self)
    }

    // MARK: - Objectifs d'activité (RG37)

    @Test("Objectif d'activité : création, trio en cours unique (409), séance seulement en kcal, valeur > 0, catégorie inconnue 404")
    func activityGoalCreation() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "objectifs@example.com")
            let t = try token(app, for: user)
            func post(_ body: String) async throws -> TestingHTTPResponse {
                try await call(app, .POST, "appios/activity-goals", body, token: t)
            }
            let created = try await post(#"{"metric":"minutes","period":"week","activityCategoryID":"\#(ActivityRef.cardio)","targetValue":150}"#)
            #expect(created.status == .created, "\(created.body.string)")
            let goal = try created.content.decode(ActivityGoalResponseDTO.self)
            #expect(goal.metric == .minutes && goal.period == .week && goal.targetValue == 150)
            #expect(goal.activityCategoryID == ActivityRef.cardio && goal.activityCategoryCode == "cardio")
            #expect(goal.validFrom == LocalDate("2026-12-02") && goal.validTo == nil && goal.createdAt == Self.now)
            #expect(created.body.string.contains(#""validTo":null"#))

            // Même trio en cours : 409 ; même métrique et période pour toutes les catégories : un autre trio
            let duplicate = try await post(#"{"metric":"minutes","period":"week","activityCategoryID":"\#(ActivityRef.cardio)","targetValue":90}"#)
            #expect(duplicate.status == .conflict)
            #expect(reason(duplicate).contains("en cours"))
            let all = try await post(#"{"metric":"minutes","period":"week","targetValue":200}"#)
            #expect(all.status == .created)
            #expect(all.body.string.contains(#""activityCategoryID":null"#) && all.body.string.contains(#""activityCategoryCode":null"#))
            #expect(try await post(#"{"metric":"minutes","period":"week","activityCategoryID":null,"targetValue":200}"#).status == .conflict)
            #expect(try await post(#"{"metric":"kcal","period":"session","activityCategoryID":"\#(ActivityRef.cardio)","targetValue":350}"#).status == .created)

            // RG37 : « par séance » seulement pour les kcal ; valeur entière strictement positive ; enum et catégorie
            #expect(try await post(#"{"metric":"minutes","period":"session","targetValue":30}"#).status == .badRequest)
            #expect(try await post(#"{"metric":"sessions","period":"session","targetValue":1}"#).status == .badRequest)
            #expect(try await post(#"{"metric":"sessions","period":"day","targetValue":0}"#).status == .badRequest)
            #expect(try await post(#"{"metric":"sessions","period":"day","targetValue":-3}"#).status == .badRequest)
            #expect(try await post(#"{"metric":"sessions","period":"day","targetValue":3000000000}"#).status == .badRequest)
            #expect(try await post(#"{"metric":"steps","period":"day","targetValue":3}"#).status == .badRequest)
            #expect(try await post(#"{"metric":"sessions","period":"month","targetValue":3}"#).status == .badRequest)
            #expect(try await post(#"{"metric":"sessions","period":"day","activityCategoryID":"\#(UUID())","targetValue":3}"#).status == .notFound)

            // GET : les objectifs en cours ; includeClosed mal formé : 400
            #expect(try await activityGoals(app, token: t).count == 3)
            #expect(try await call(app, .GET, "appios/activity-goals?includeClosed=oui", token: t).status == .badRequest)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity_goal WHERE id_user = \(bind: try user.requireID())") == 3)
        }
    }

    @Test("Objectif d'activité : versions (clos la veille, modifié sur place le jour même), suppression, déjà clos 409, RG09 404")
    func activityGoalVersions() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "versions-activite@example.com")
            let t = try token(app, for: user)
            app.clock = FixedClock(instant: day(-2))   // lundi 30/11
            let old = try await call(app, .POST, "appios/activity-goals", #"{"metric":"sessions","period":"week","targetValue":3}"#, token: t)
                .content.decode(ActivityGoalResponseDTO.self)
            #expect(old.validFrom == LocalDate("2026-11-30"))
            app.clock = FixedClock(instant: Self.now)

            // Né le 30/11 et modifié le 2/12 : ancienne ligne close au 1/12, nouvelle ligne à partir du 2/12
            let patched = try await call(app, .PATCH, "appios/activity-goals/\(old.id)", #"{"targetValue":4}"#, token: t)
            #expect(patched.status == .ok, "\(patched.body.string)")
            let current = try patched.content.decode(ActivityGoalResponseDTO.self)
            #expect(current.id != old.id && current.targetValue == 4 && current.metric == .sessions && current.period == .week)
            #expect(current.validFrom == LocalDate("2026-12-02") && current.validTo == nil && current.activityCategoryID == nil)
            #expect(try await activityGoals(app, token: t).map(\.id) == [current.id])
            let withClosed = try await activityGoals(app, token: t, "?includeClosed=true")
            #expect(withClosed.map(\.id) == [current.id, old.id])
            #expect(withClosed.last?.validTo == LocalDate("2026-12-01") && withClosed.last?.targetValue == 3)

            // Né le 2/12 et modifié le même jour : modifié sur place, aucune nouvelle ligne
            let inPlace = try await call(app, .PATCH, "appios/activity-goals/\(current.id)", #"{"targetValue":5}"#, token: t)
                .content.decode(ActivityGoalResponseDTO.self)
            #expect(inPlace.id == current.id && inPlace.targetValue == 5 && inPlace.validFrom == LocalDate("2026-12-02"))
            // Valeur identique : rien ne change
            #expect(try await call(app, .PATCH, "appios/activity-goals/\(current.id)", #"{"targetValue":5}"#, token: t)
                .content.decode(ActivityGoalResponseDTO.self).id == current.id)
            #expect(try await activityGoals(app, token: t, "?includeClosed=true").count == 2)

            // Un objectif déjà clos : 409 pour PATCH et DELETE ; valeur invalide ou absente : 400
            #expect(try await call(app, .PATCH, "appios/activity-goals/\(old.id)", #"{"targetValue":6}"#, token: t).status == .conflict)
            #expect(try await call(app, .DELETE, "appios/activity-goals/\(old.id)", token: t).status == .conflict)
            #expect(try await call(app, .PATCH, "appios/activity-goals/\(current.id)", #"{"targetValue":0}"#, token: t).status == .badRequest)
            #expect(try await call(app, .PATCH, "appios/activity-goals/\(current.id)", #"{}"#, token: t).status == .badRequest)
            #expect(try await call(app, .PATCH, "appios/activity-goals/pas-un-uuid", #"{"targetValue":2}"#, token: t).status == .badRequest)

            // RG09 : l'objectif d'un autre compte répond 404, en lecture comme en écriture
            let other = try await makeUser(app, email: "versions-autre@example.com")
            let o = try token(app, for: other)
            #expect(try await activityGoals(app, token: o, "?includeClosed=true").isEmpty)
            #expect(try await call(app, .PATCH, "appios/activity-goals/\(current.id)", #"{"targetValue":9}"#, token: o).status == .notFound)
            #expect(try await call(app, .DELETE, "appios/activity-goals/\(current.id)", token: o).status == .notFound)
            #expect(try await call(app, .DELETE, "appios/activity-goals/\(UUID())", token: t).status == .notFound)

            // Suppression le jour de la création : ligne supprimée ; l'ancienne version close reste
            #expect(try await call(app, .DELETE, "appios/activity-goals/\(current.id)", token: t).status == .noContent)
            #expect(try await activityGoals(app, token: t, "?includeClosed=true").map(\.id) == [old.id])

            // Suppression d'un objectif né plus tôt : clos à la veille, pour les bilans passés
            app.clock = FixedClock(instant: day(-1))
            let monthly = try await call(app, .POST, "appios/activity-goals", #"{"metric":"kcal","period":"day","targetValue":300}"#, token: t)
                .content.decode(ActivityGoalResponseDTO.self)
            app.clock = FixedClock(instant: Self.now)
            #expect(try await call(app, .DELETE, "appios/activity-goals/\(monthly.id)", token: t).status == .noContent)
            let closed = try await activityGoals(app, token: t, "?includeClosed=true").first { $0.id == monthly.id }
            #expect(closed?.validFrom == LocalDate("2026-12-01") && closed?.validTo == LocalDate("2026-12-01"))
            #expect(try await activityGoals(app, token: t).isEmpty)
            // Le même trio peut repartir le jour même
            #expect(try await call(app, .POST, "appios/activity-goals", #"{"metric":"kcal","period":"day","targetValue":250}"#, token: t).status == .created)
        }
    }

    // MARK: - Rappels (RG42)

    @Test("Rappels : quatre réglages (recréés s'ils manquent), heure hh:mm en colonne TIME, champs absents inchangés, 400")
    func reminderSettingsRules() async throws {
        try await withAuthApp { app in
            // makeUser n'écrit pas de réglages : ils sont recréés à la volée (hypothèse H21)
            let user = try await makeUser(app, email: "rappels@example.com")
            let t = try token(app, for: user)
            let userID = try user.requireID()
            let initial = try await reminderSettings(app, token: t)
            #expect(initial.map(\.kind) == [.workoutReminder, .weighInReminder, .motivation, .eveningEncouragement])
            #expect(initial.allSatisfy { $0.isEnabled && $0.sendTime == "18:00" })
            #expect(try await reminderSettings(app, token: t) == initial)

            func patch(_ kind: String, _ body: String) async throws -> TestingHTTPResponse {
                try await call(app, .PATCH, "appios/reminder-settings/\(kind)", body, token: t)
            }
            var res = try await patch("weigh_in_reminder", #"{"sendTime":"07:30"}"#)
            #expect(res.status == .ok, "\(res.body.string)")
            var setting = try res.content.decode(ReminderSettingResponseDTO.self)
            #expect(setting.kind == .weighInReminder && setting.isEnabled && setting.sendTime == "07:30")
            #expect(setting.id == initial[1].id)
            res = try await patch("weigh_in_reminder", #"{"isEnabled":false}"#)
            setting = try res.content.decode(ReminderSettingResponseDTO.self)
            #expect(!setting.isEnabled && setting.sendTime == "07:30")
            #expect(try await count(app, """
                SELECT COUNT(*) AS n FROM reminder_setting
                WHERE id_user = \(bind: userID) AND kind = 'weigh_in_reminder' AND send_time = '07:30:00' AND NOT is_enabled
                """) == 1)
            res = try await patch("evening_encouragement", #"{"isEnabled":true,"sendTime":"23:59"}"#)
            #expect(try res.content.decode(ReminderSettingResponseDTO.self).sendTime == "23:59")

            // Type inconnu, corps vide, champ null, heure hors motif : 400
            #expect(try await patch("daily_digest", #"{"isEnabled":false}"#).status == .badRequest)
            #expect(try await patch("motivation", #"{}"#).status == .badRequest)
            #expect(try await patch("motivation", #"{"isEnabled":null}"#).status == .badRequest)
            for bad in ["24:00", "7:30", "07:60", "07:30:00", "0730", "ab:cd", "٠٧:٣٠"] {
                #expect(try await patch("motivation", #"{"sendTime":"\#(bad)"}"#).status == .badRequest, "\(bad)")
            }

            // Réglage disparu : recréé à la volée puis modifié (pas de 404 dans le contrat)
            try await (app.db as! any SQLDatabase).raw("""
                DELETE FROM reminder_setting WHERE id_user = \(bind: userID) AND kind = 'motivation'
                """).run()
            res = try await patch("motivation", #"{"isEnabled":false}"#)
            #expect(res.status == .ok)
            setting = try res.content.decode(ReminderSettingResponseDTO.self)
            #expect(!setting.isEnabled && setting.sendTime == "18:00" && setting.id != initial[2].id)
            #expect(try await reminderSettings(app, token: t).map { "\($0.kind.rawValue) \($0.isEnabled) \($0.sendTime)" } == [
                "workout_reminder true 18:00", "weigh_in_reminder false 07:30", "motivation false 18:00", "evening_encouragement true 23:59"])

            // Les réglages d'un autre compte sont les siens
            let other = try await makeUser(app, email: "rappels-autre@example.com")
            let mine = try await reminderSettings(app, token: try token(app, for: other))
            #expect(mine.allSatisfy { $0.isEnabled && $0.sendTime == "18:00" })
            #expect(Set(mine.map(\.id)).isDisjoint(with: initial.map(\.id)))
        }
    }
}
