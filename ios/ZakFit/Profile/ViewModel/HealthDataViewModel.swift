import Foundation
import Observation

// Données de santé (40:1094) : l'accord en cours et son retrait (RG11). Sans accord, l'écran propose de le donner.
@MainActor
@Observable
final class HealthDataViewModel {
    private(set) var state: LoadState<HealthConsent?> = .idle
    private(set) var isSubmitting = false
    private(set) var error: AppError?
    // Retrait fait : l'écran le confirme.
    private(set) var didWithdraw = false

    private let service: HealthConsentService
    private let session: SessionStore

    // L'onglet Objectifs n'est pas prévenu : il relit l'état du serveur dans son .task, au retour sur sa page.
    init(service: HealthConsentService, session: SessionStore) {
        self.service = service
        self.session = session
    }

    var activeConsent: HealthConsent? { state.loadedValue ?? nil }

    func load() async {
        if state.loadedValue == nil { state = .loading }
        do {
            let consents = try await service.fetchConsents()
            state = .loaded(consents.first(where: \.isActive))
        } catch let error as AppError {
            if !session.handle(error) { state = .failed(error) }
        } catch {}
    }

    // « Retirer mon accord », après la confirmation de l'écran. Le profil local passe sans consentement.
    func withdraw() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        error = nil
        do {
            _ = try await service.withdrawConsent()
            markConsent(active: false)
            didWithdraw = true
            state = .loaded(nil)
        } catch AppError.conflict(reason: .noActiveHealthConsent) {
            // Déjà retiré (autre appareil) : le serveur est déjà en objectif saisi.
            markConsent(active: false)
            didWithdraw = true
            state = .loaded(nil)
        } catch let error as AppError {
            if !session.handle(error) { self.error = error }
        } catch {}
    }

    // « Donner mon accord » : le même texte que le consentement du démarrage.
    func grant() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        error = nil
        do {
            let consent = try await service.grantConsent(textVersion: HealthConsent.currentTextVersion)
            markConsent(active: true)
            didWithdraw = false
            state = .loaded(consent)
        } catch AppError.conflict(reason: .healthConsentAlreadyActive) {
            // Déjà donné (autre appareil) : même relecture que pour un retrait déjà fait.
            markConsent(active: true)
            await load()
        } catch let error as AppError {
            if !session.handle(error) { self.error = error }
        } catch {}
    }

    private func markConsent(active: Bool) {
        guard let profile = session.user else { return }
        session.updateProfile(profile.replacing(healthConsentActive: active))
    }
}
