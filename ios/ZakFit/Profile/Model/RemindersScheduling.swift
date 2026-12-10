import Foundation

// Rappels programmés à l'ouverture de la session (RG42, relecture du lot B, R3) : après une connexion sur un autre
// iPhone ou une réinstallation, les notifications suivent les réglages du serveur sans attendre l'onglet Objectifs.
// L'autorisation n'est pas demandée ici : elle l'est au questionnaire et dans l'écran Rappels.
enum RemindersScheduling {
    @MainActor
    static func rescheduleAtSessionStart(
        session: SessionStore,
        service: ReminderSettingsService,
        notifications: LocalNotificationScheduler
    ) async {
        guard session.isLoggedIn else { return }
        do {
            let settings = try await service.fetchReminderSettings()
            await notifications.schedule(settings)
            // Déconnexion pendant la programmation : le `cancelAll` de ZakFitApp a pu passer avant nos ajouts.
            if !session.isLoggedIn {
                await notifications.cancelAll()
            }
        } catch let error as AppError {
            // 401 ou 403 : fin de session. Autre échec : silencieux, Objectifs reprogrammera à son ouverture.
            session.handle(error)
        } catch {}
    }
}
