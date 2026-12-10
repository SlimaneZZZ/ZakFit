import Foundation
import Observation

// Écran « App Santé » des réglages (pas de maquette) : état, autorisation, import et dernier bilan.
// Aucun appel HealthKit tant que le profil ne porte pas un consentement santé actif (RG10) ;
// l'import vérifie en plus le consentement auprès de l'API juste avant de lire Santé.
@MainActor
@Observable
final class HealthSettingsViewModel {
    // nil : pas encore lu, ou pas consulté faute de consentement.
    private(set) var authorization: HealthAuthorizationState?
    private(set) var isRequestingAuthorization = false
    private(set) var authorizationFailed = false

    let importStore: HealthImportStore
    private let healthService: HealthKitService
    private let session: SessionStore

    init(healthService: HealthKitService, importStore: HealthImportStore, session: SessionStore) {
        self.healthService = healthService
        self.importStore = importStore
        self.session = session
    }

    // Pendant la visite, Santé n'est jamais lu : l'écran le montre indisponible.
    var isAvailable: Bool { !session.isGuest && healthService.isAvailable }

    var consentActive: Bool { session.user?.healthConsentActive ?? false }

    var canRequestAuthorization: Bool {
        consentActive && isAvailable && !isRequestingAuthorization && authorization == .notRequested
    }

    // Sans consentement, le bouton reste actif : l'import répond alors par le message du 409, sans lire Santé.
    var canImport: Bool { isAvailable && !importStore.isImporting && !isRequestingAuthorization }

    func load() async {
        guard isAvailable else {
            authorization = .unavailable
            return
        }
        guard consentActive else {
            authorization = nil
            return
        }
        authorization = await healthService.authorizationState()
    }

    // « Autoriser l'accès à Santé » : la feuille de Santé, type par type.
    func requestAuthorization() async {
        guard canRequestAuthorization else { return }
        isRequestingAuthorization = true
        authorizationFailed = false
        defer { isRequestingAuthorization = false }
        do {
            try await healthService.requestAuthorization()
        } catch {
            authorizationFailed = true
        }
        authorization = await healthService.authorizationState()
    }

    func importNow() async {
        await importStore.importNow(session: session)
        if consentActive, isAvailable, importStore.appError == nil {
            authorization = await healthService.authorizationState()
        }
    }
}
