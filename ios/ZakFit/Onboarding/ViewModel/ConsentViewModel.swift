import Foundation
import Observation

@MainActor
@Observable
final class ConsentViewModel {
    private(set) var error: AppError?
    private(set) var isSubmitting = false

    private let service: HealthConsentService
    private let session: SessionStore

    init(service: HealthConsentService, session: SessionStore) {
        self.service = service
        self.session = session
    }

    // « J'accepte » : POST /appios/health-consents, version du texte affiché (même version en fr et en).
    func accept() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        error = nil
        do {
            _ = try await service.grantConsent(textVersion: HealthConsent.currentTextVersion)
            session.finishConsent(granted: true)
        } catch AppError.conflict(reason: .healthConsentAlreadyActive) {
            // Déjà accepté (double envoi, autre appareil) : le résultat est le même.
            session.finishConsent(granted: true)
        } catch let error as AppError {
            if !session.handle(error) {
                self.error = error
            }
        } catch {
            // Tâche annulée : rien à afficher.
        }
    }

    // « Continuer sans » et « Plus tard » : rien n'est envoyé, on arrive sur les onglets.
    func skip() {
        guard !isSubmitting else { return }
        session.finishConsent(granted: false)
    }
}
