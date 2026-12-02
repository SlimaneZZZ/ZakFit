import Fluent
import Foundation
import SQLKit

/// Donner ou retirer le consentement santé (RG10, RG11), chaque fois en une transaction
enum ConsentService {
    /// Enregistre le consentement et crée le profil de santé vide que l'app remplit ensuite
    static func grant(textVersion: String, user: User, now: Date, on database: any Database) async throws -> HealthConsent {
        let userID = try user.requireID()
        do {
            return try await database.transaction { db in
                try await lockAccount(userID: userID, on: db)
                guard try await activeConsent(userID: userID, on: db) == nil else {
                    throw HealthError.consentAlreadyActive
                }
                let consent = HealthConsent(textVersion: textVersion, grantedAt: now, userID: userID)
                try await consent.create(on: db)
                if try await HealthProfile.query(on: db).filter(\.$userID == userID).first() == nil {
                    try await HealthProfile(userID: userID, now: now).create(on: db)
                }
                return consent
            }
        } catch where String(reflecting: error).contains("uq_health_consent_active") {
            // Deux demandes simultanées : l'index unique de la base tranche
            throw HealthError.consentAlreadyActive
        }
    }

    /// RG11 : retire le consentement et efface ce qui en dépend. Renvoie le décompte de ce qui a été effacé.
    static func withdraw(user: User, now: Date, on database: any Database) async throws -> WithdrawHealthConsentResponseDTO {
        let userID = try user.requireID()
        let today = LocalDate(now, in: user.zone)
        return try await database.transaction { db in
            let sql = db as! any SQLDatabase
            // Verrou du compte en premier : une seconde demande simultanée attend ici, puis voit le consentement
            // déjà retiré et reçoit 409, au lieu de renvoyer un décompte de lignes qu'elle n'a pas effacées.
            try await lockAccount(userID: userID, on: db)
            guard let consent = try await activeConsent(userID: userID, on: db) else {
                throw HealthError.noActiveConsent
            }
            consent.withdrawnAt = now
            try await consent.save(on: db)

            /// Nombre de lignes touchées par l'instruction, lu sur la même connexion (la transaction)
            func affected(_ query: SQLQueryString) async throws -> Int {
                try await sql.raw(query).run()
                return try await sql.raw("SELECT ROW_COUNT() AS n").first()?.decode(column: "n", as: Int.self) ?? 0
            }

            // Profil de santé : mensurations, régimes, préférence de viande ; ses allergènes partent en cascade
            let profiles = try await affected("DELETE FROM health_profile WHERE id_user = \(bind: userID)")
            // Pesées saisies ou importées
            let weighIns = try await affected("DELETE FROM weigh_in WHERE id_user = \(bind: userID)")
            // Séances et énergie active importées de Santé
            let imported = try await affected("DELETE FROM activity WHERE id_user = \(bind: userID) AND source = 'health'")
            let energyDays = try await affected("DELETE FROM daily_active_energy WHERE id_user = \(bind: userID)")
            // Kcal estimées des séances saisies : elles dérivent du poids, elles passent à « non renseignées »
            let estimated = try await affected("""
                UPDATE activity SET kcal = NULL, kcal_status = 'unknown', updated_at = \(bind: now)
                WHERE id_user = \(bind: userID) AND kcal_status = 'estimated'
                """)

            // Objectif calorique : mode saisi, versions calculées effacées
            let goal = try await calorieGoalAfterWithdrawal(userID: userID, today: today, now: now, on: sql)

            return WithdrawHealthConsentResponseDTO(
                consent: try HealthConsentResponseDTO(consent),
                erased: .init(healthProfile: profiles > 0, weighIns: weighIns, importedActivities: imported,
                              activeEnergyDays: energyDays, estimatedKcalCleared: estimated,
                              computedTargetVersions: goal.computedVersions),
                calorieGoalMode: goal.mode,
                manualKcal: goal.manualKcal
            )
        }
    }

    /// Verrouille la ligne du compte jusqu'à la fin de la transaction (SELECT … FOR UPDATE sur la clé primaire).
    /// Les écritures du consentement et du profil de santé d'un même compte passent ainsi l'une après l'autre.
    /// Un verrou sur `health_consent` prendrait aussi l'intervalle de l'index, et deux retraits simultanés
    /// finissaient en interblocage (constaté par le test des retraits simultanés).
    static func lockAccount(userID: UUID, on db: any Database) async throws {
        _ = try await (db as! any SQLDatabase).raw("SELECT id_user FROM `user` WHERE id_user = \(bind: userID) FOR UPDATE").first()
    }

    static func activeConsent(userID: UUID, on db: any Database) async throws -> HealthConsent? {
        try await HealthConsent.query(on: db)
            .filter(\.$userID == userID)
            .filter(\.$withdrawnAt == nil)
            .first()
    }

    private struct GoalOutcome {
        let mode: CalorieGoalMode?
        let manualKcal: Int?
        let computedVersions: Int
    }

    /// RG11 : l'objectif passe en mode saisi, avec la dernière valeur calculée ramenée entre 1 200 et 6 000 kcal.
    /// Sans version calculée, la valeur vient des macros de l'objectif (4, 4 et 9 kcal par gramme).
    /// Le changement de mode crée une version datée du jour local (RG52).
    private static func calorieGoalAfterWithdrawal(userID: UUID, today: LocalDate, now: Date,
                                                    on sql: any SQLDatabase) async throws -> GoalOutcome {
        guard let goal = try await sql.raw("""
            SELECT id_calorie_goal, mode, manual_kcal, protein_g_target, carbs_g_target, fat_g_target
            FROM calorie_goal WHERE id_user = \(bind: userID) FOR UPDATE
            """).first() else {
            return GoalOutcome(mode: nil, manualKcal: nil, computedVersions: 0)
        }
        let goalID = try goal.decode(column: "id_calorie_goal", as: UUID.self)
        let mode = try goal.decode(column: "mode", as: CalorieGoalMode.self)
        let protein = try goal.decode(column: "protein_g_target", as: Int.self)
        let carbs = try goal.decode(column: "carbs_g_target", as: Int.self)
        let fat = try goal.decode(column: "fat_g_target", as: Int.self)

        var manualKcal = try goal.decode(column: "manual_kcal", as: Int?.self)
        if mode == .computed {
            let lastComputed = try await sql.raw("""
                SELECT kcal_target FROM calorie_target_history
                WHERE id_calorie_goal = \(bind: goalID) AND mode = 'computed'
                ORDER BY effective_from DESC LIMIT 1
                """).first()?.decode(column: "kcal_target", as: Int.self)
            let kcal = min(max(lastComputed ?? (4 * protein + 4 * carbs + 9 * fat), 1200), 6000)
            manualKcal = kcal
            try await sql.raw("""
                UPDATE calorie_goal SET mode = 'manual', manual_kcal = \(bind: kcal), updated_at = \(bind: now)
                WHERE id_calorie_goal = \(bind: goalID)
                """).run()
        }

        try await sql.raw("""
            DELETE FROM calorie_target_history WHERE id_calorie_goal = \(bind: goalID) AND mode = 'computed'
            """).run()
        let computed = try await sql.raw("SELECT ROW_COUNT() AS n").first()?.decode(column: "n", as: Int.self) ?? 0

        if mode == .computed, let kcal = manualKcal {
            try await sql.raw("""
                INSERT INTO calorie_target_history
                  (id_calorie_target_history, effective_from, kcal_target, protein_g_target, carbs_g_target, fat_g_target, mode, id_calorie_goal)
                VALUES (\(bind: UUID()), \(bind: today), \(bind: kcal), \(bind: protein), \(bind: carbs), \(bind: fat), 'manual', \(bind: goalID))
                ON DUPLICATE KEY UPDATE kcal_target = VALUES(kcal_target), protein_g_target = VALUES(protein_g_target),
                  carbs_g_target = VALUES(carbs_g_target), fat_g_target = VALUES(fat_g_target), mode = 'manual'
                """).run()
        }
        return GoalOutcome(mode: .manual, manualKcal: manualKcal, computedVersions: computed)
    }
}
