import Foundation

// Rappels programmés à l'ouverture de la session (RG42, relecture du lot B, R3) : après une connexion sur un autre
// iPhone ou une réinstallation, les notifications suivent les réglages du serveur sans attendre l'onglet Objectifs.
// L'autorisation n'est pas demandée ici : elle l'est au questionnaire et dans l'écran Rappels.
// Appelée par MainTabView : `.task { await RemindersScheduling.rescheduleAtSessionStart(environment: environment) }`.
enum RemindersScheduling {
    @MainActor
    static func rescheduleAtSessionStart(environment: AppEnvironment) async {
        let session = environment.session
        guard case .signedIn = session.state else { return }
        let generation = session.generation
        do {
            let settings = try await environment.reminderSettingsRepository.fetchReminderSettings()
            guard generation == session.generation else { return }
            await environment.notificationScheduler.schedule(settings)
            // Déconnexion pendant la programmation : le `cancelAll` de RootView a pu passer avant nos ajouts.
            // On retire donc nos rappels (relecture R2, m5). Si un autre compte est déjà connecté, sa propre
            // programmation remplace tout : on n'y touche pas.
            if generation != session.generation, case .signedOut = session.state {
                await environment.notificationScheduler.cancelAll()
            }
        } catch let error as AppError {
            // 401 ou 403 : fin de session. Autre échec : silencieux, Objectifs reprogrammera à son ouverture.
            session.handle(error, from: generation)
        } catch {}
    }
}
