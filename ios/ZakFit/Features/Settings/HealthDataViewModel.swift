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

    @ObservationIgnored private let repository: any HealthConsentRepository
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let onWithdrawn: @MainActor (ConsentWithdrawal) -> Void
    @ObservationIgnored private let onGranted: @MainActor () async -> Void

    init(
        repository: any HealthConsentRepository,
        session: SessionStore,
        onWithdrawn: @escaping @MainActor (ConsentWithdrawal) -> Void = { _ in },
        onGranted: @escaping @MainActor () async -> Void = {}
    ) {
        self.repository = repository
        self.session = session
        self.onWithdrawn = onWithdrawn
        self.onGranted = onGranted
    }

    var activeConsent: HealthConsent? { state.loadedValue ?? nil }

    func load() async {
        if state.loadedValue == nil { state = .loading }
        let generation = session.generation
        do {
            let consents = try await repository.fetchConsents()
            guard generation == session.generation else { return }
            state = .loaded(consents.first(where: \.isActive))
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) { state = .failed(error) }
        } catch {}
    }

    // « Retirer mon accord », après la confirmation de l'écran. Le profil local passe sans consentement.
    func withdraw() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        error = nil
        let generation = session.generation
        do {
            let withdrawal = try await repository.withdrawConsent()
            guard generation == session.generation else { return }
            markConsent(active: false, generation: generation)
            onWithdrawn(withdrawal)
            didWithdraw = true
            state = .loaded(nil)
        } catch AppError.conflict(reason: .noActiveHealthConsent) {
            // Déjà retiré (autre appareil) : le résultat est le même.
            markConsent(active: false, generation: generation)
            state = .loaded(nil)
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) { self.error = error }
        } catch {}
    }

    // « Donner mon accord » : le même texte que le consentement du démarrage.
    func grant() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        error = nil
        let generation = session.generation
        do {
            let consent = try await repository.grantConsent(textVersion: HealthConsent.currentTextVersion)
            guard generation == session.generation else { return }
            markConsent(active: true, generation: generation)
            didWithdraw = false
            state = .loaded(consent)
            await onGranted()
        } catch AppError.conflict(reason: .healthConsentAlreadyActive) {
            markConsent(active: true, generation: generation)
            await load()
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) { self.error = error }
        } catch {}
    }

    private func markConsent(active: Bool, generation: SessionGeneration) {
        guard case .signedIn(let profile) = session.state else { return }
        session.updateProfile(profile.replacing(healthConsentActive: active), from: generation)
    }
}
