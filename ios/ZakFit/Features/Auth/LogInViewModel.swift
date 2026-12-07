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

    @ObservationIgnored private let authRepository: any AuthRepository
    @ObservationIgnored private let session: SessionStore

    init(
        authRepository: any AuthRepository,
        session: SessionStore,
        prefilledEmail: String? = nil,
        notice: SessionNotice? = nil
    ) {
        self.authRepository = authRepository
        self.session = session
        self.email = prefilledEmail ?? ""
        self.banner = notice?.error
    }

    var canSubmit: Bool {
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty && !isSubmitting
    }

    // Le fuseau de l'appareil est envoyé par le dépôt (RG23).
    func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let profile = try await authRepository.logIn(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password
            )
            banner = nil
            session.didLogIn(profile)
        } catch let error as AppError {
            banner = error
            // Comme la maquette 38:365 : le mot de passe refusé est effacé, l'email reste.
            if error == .invalidCredentials { password = "" }
        } catch {
            // Tâche annulée : rien à afficher.
        }
    }
}
