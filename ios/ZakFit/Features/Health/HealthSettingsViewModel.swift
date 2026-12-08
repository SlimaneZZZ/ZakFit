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
    @ObservationIgnored private let healthService: any HealthService
    @ObservationIgnored private let session: SessionStore

    init(healthService: any HealthService, importStore: HealthImportStore, session: SessionStore) {
        self.healthService = healthService
        self.importStore = importStore
        self.session = session
    }

    convenience init(environment: AppEnvironment) {
        self.init(healthService: environment.healthService, importStore: environment.healthImport, session: environment.session)
    }

    var isAvailable: Bool { importStore.reader.isAvailable }

    var consentActive: Bool {
        if case .signedIn(let profile) = session.state { return profile.healthConsentActive }
        return false
    }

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
        authorization = await importStore.reader.authorizationState()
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
        authorization = await importStore.reader.authorizationState()
    }

    func importNow() async {
        await importStore.importNow(session: session)
        if consentActive, isAvailable, importStore.appError == nil {
            authorization = await importStore.reader.authorizationState()
        }
    }
}
