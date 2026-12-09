import Foundation

// Lot Profil (jalon 3) : compte, profil de santé, objectifs, pesées, rappels et retrait du consentement.
extension APIRequest {
    // MARK: Compte

    // 409 : email déjà pris. 400 : nom ou email mal formé.
    static func updateProfile(_ body: UpdateProfileRequest) -> APIRequest {
        APIRequest(method: .patch, path: "/appios/profile", access: .authenticated, body: body, conflictReason: .emailTaken)
    }

    // 200 : nouveau jeton, même corps que la connexion (LoginResponse) ; les jetons émis avant sont révoqués (RG08).
    // 400 : mot de passe actuel faux, nouveau trop faible ou confirmation différente.
    static func updatePassword(_ body: UpdatePasswordRequest) -> APIRequest {
        APIRequest(method: .patch, path: "/appios/profile/password", access: .authenticated, body: body)
    }

    // 400 : fuseau inconnu.
    static func updateTimeZone(_ body: UpdateTimeZoneRequest) -> APIRequest {
        APIRequest(method: .patch, path: "/appios/profile/time-zone", access: .authenticated, body: body)
    }

    // 204 sans corps. 400 : mot de passe faux (la session continue). 429 : 10 essais par heure.
    static func deleteAccount(_ body: PasswordConfirmationRequest) -> APIRequest {
        APIRequest(method: .delete, path: "/appios/profile", access: .authenticated, body: body)
    }

    // MARK: Consentement

    static func withdrawHealthConsent() -> APIRequest {
        APIRequest(
            method: .patch,
            path: "/appios/health-consents/withdraw",
            access: .authenticated,
            conflictReason: .noActiveHealthConsent
        )
    }

    // MARK: Profil de santé (409 sans consentement)

    static func healthProfile() -> APIRequest {
        APIRequest(method: .get, path: "/appios/health-profile", access: .authenticated, conflictReason: .healthConsentRequired)
    }

    static func updateHealthProfile(_ body: UpdateHealthProfileRequest) -> APIRequest {
        APIRequest(
            method: .patch,
            path: "/appios/health-profile",
            access: .authenticated,
            body: body,
            conflictReason: .healthConsentRequired
        )
    }

    // MARK: Objectif calorique

    // 404 tant qu'aucun objectif n'est défini.
    static func calorieGoal() -> APIRequest {
        APIRequest(method: .get, path: "/appios/calorie-goal", access: .authenticated)
    }

    // 409 en mode calculé : consentement, profil complet ou pesée manquants.
    static func saveCalorieGoal(_ body: SaveCalorieGoalRequest) -> APIRequest {
        APIRequest(
            method: .put,
            path: "/appios/calorie-goal",
            access: .authenticated,
            body: body,
            conflictReason: .computedGoalUnavailable
        )
    }

    // MARK: Objectifs d'activité

    static func activityGoals() -> APIRequest {
        APIRequest(method: .get, path: "/appios/activity-goals", access: .authenticated)
    }

    static func createActivityGoal(_ body: CreateActivityGoalRequest) -> APIRequest {
        APIRequest(
            method: .post,
            path: "/appios/activity-goals",
            access: .authenticated,
            body: body,
            conflictReason: .activityGoalAlreadyCurrent
        )
    }

    // Nouvelle version de l'objectif (RG37).
    static func updateActivityGoal(id: UUID, _ body: UpdateActivityGoalRequest) -> APIRequest {
        APIRequest(method: .patch, path: "/appios/activity-goals/\(id.uuidString.lowercased())", access: .authenticated, body: body)
    }

    // 204 sans corps.
    static func deleteActivityGoal(id: UUID) -> APIRequest {
        APIRequest(method: .delete, path: "/appios/activity-goals/\(id.uuidString.lowercased())", access: .authenticated)
    }

    static func activityGoalCategories() -> APIRequest {
        APIRequest(method: .get, path: "/appios/activity-categories", access: .authenticated)
    }

    // Progression des objectifs : tableau de bord du jour du profil.
    static func dashboardGoals() -> APIRequest {
        APIRequest(method: .get, path: "/appios/dashboard", access: .authenticated)
    }

    // MARK: Pesées (409 sans consentement)

    static func weighIns(from: LocalDate, to: LocalDate) -> APIRequest {
        APIRequest(
            method: .get,
            path: "/appios/weigh-ins",
            query: [URLQueryItem(name: "from", value: from.description), URLQueryItem(name: "to", value: to.description)],
            access: .authenticated,
            conflictReason: .healthConsentRequired
        )
    }

    // 201 créée, 200 si la pesée du jour est remplacée. 409 si le jour est pris sans confirmation.
    static func createWeighIn(_ body: CreateWeighInRequest) -> APIRequest {
        APIRequest(
            method: .post,
            path: "/appios/weigh-ins",
            access: .authenticated,
            body: body,
            conflictReason: body.replaceExisting ? .healthConsentRequired : .weighInDayTaken
        )
    }

    // MARK: Rappels

    static func reminderSettings() -> APIRequest {
        APIRequest(method: .get, path: "/appios/reminder-settings", access: .authenticated)
    }

    static func updateReminderSetting(kind: ReminderKind, _ body: UpdateReminderSettingRequest) -> APIRequest {
        APIRequest(method: .patch, path: "/appios/reminder-settings/\(kind.rawValue)", access: .authenticated, body: body)
    }
}
