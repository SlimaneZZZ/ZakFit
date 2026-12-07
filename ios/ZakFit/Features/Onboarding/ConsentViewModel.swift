import Foundation
import Observation

@MainActor
@Observable
final class ConsentViewModel {
    private(set) var error: AppError?
    private(set) var isSubmitting = false

    @ObservationIgnored private let repository: any HealthConsentRepository
    @ObservationIgnored private let session: SessionStore

    init(repository: any HealthConsentRepository, session: SessionStore) {
        self.repository = repository
        self.session = session
    }

    // « J'accepte » : POST /appios/health-consents, version du texte affiché (même version en fr et en).
    func accept() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        error = nil
        // Lue avant la requête : la réponse d'une session close ne touche pas la suivante.
        let generation = session.generation
        do {
            _ = try await repository.grantConsent(textVersion: HealthConsent.currentTextVersion)
            session.finishConsent(granted: true, from: generation)
        } catch AppError.conflict(reason: .healthConsentAlreadyActive) {
            // Déjà accepté (double envoi, autre appareil) : le résultat est le même.
            session.finishConsent(granted: true, from: generation)
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                self.error = error
            }
        } catch {
            // Tâche annulée : rien à afficher.
        }
    }

    // « Continuer sans » et « Plus tard » : rien n'est envoyé, on arrive sur les onglets.
    func skip() {
        guard !isSubmitting else { return }
        session.finishConsent(granted: false, from: session.generation)
    }
}
