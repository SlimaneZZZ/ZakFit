import Foundation
import Observation

@MainActor
@Observable
final class LogInViewModel {
    enum Field: Hashable {
        case email
        case password
    }

    var email: String
    var password = ""

    // Bandeau : erreur de connexion, ou raison d'un retour forcé (session expirée, compte bloqué).
    private(set) var banner: AppError?
    private(set) var isSubmitting = false

    private let session: SessionStore

    init(
        session: SessionStore,
        prefilledEmail: String? = nil,
        notice: AppError? = nil
    ) {
        self.session = session
        self.email = prefilledEmail ?? ""
        self.banner = notice
    }

    var canSubmit: Bool {
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty && !isSubmitting
    }

    // Le fuseau de l'appareil est envoyé par AuthService (RG23). Pas de navigation après le succès :
    // SessionStore.user est rempli, et ZakFitApp bascule tout seul sur les onglets.
    func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await session.login(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
            banner = nil
        } catch let error as AppError {
            banner = error
            // Comme la maquette 38:365 : le mot de passe refusé est effacé, l'email reste.
            if error == .invalidCredentials { password = "" }
        } catch {
            // Tâche annulée : rien à afficher.
        }
    }
}
