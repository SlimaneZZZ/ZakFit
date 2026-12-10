import Foundation
import Observation

// État de l'import pour la session : dernier bilan et fenêtre, en mémoire seulement (rien sur le disque).
// Partagé par l'écran App Santé et l'import automatique à l'ouverture des onglets. Rien n'est importé pendant la visite.
@MainActor
@Observable
final class HealthImportStore {
    private(set) var lastSummary: HealthImportSummary?
    private(set) var lastImportAt: Date?
    // Imports réussis depuis le lancement : un import terminé se voit même à la même heure.
    private(set) var completedImports = 0
    private(set) var isImporting = false
    private(set) var appError: AppError?
    private(set) var healthError: HealthImportError?

    private let importer: HealthImporter
    private var nextStart: Date?
    // Compte auquel appartiennent la fenêtre et le bilan : un autre compte repart de zéro.
    private var ownerID: UUID?

    init(importer: HealthImporter) {
        self.importer = importer
    }

    var healthKit: HealthKitService { importer.healthKit }

    // « Importer maintenant ». Le message d'échec reste affiché jusqu'au prochain essai.
    func importNow(session: SessionStore) async {
        guard session.isLoggedIn, let profile = session.user, !isImporting else { return }
        adopt(profile)
        isImporting = true
        appError = nil
        healthError = nil
        defer { isImporting = false }
        do {
            let timeZone = TimeZone(identifier: profile.timeZone) ?? .current
            let outcome = try await importer.run(since: nextStart, timeZone: timeZone)
            // Déconnexion pendant l'import : le bilan n'appartient plus au compte affiché.
            guard session.user?.id == profile.id else { return }
            lastSummary = outcome.summary
            lastImportAt = Date()
            completedImports += 1
            nextStart = outcome.nextStart
        } catch let error as AppError {
            if !session.handle(error) {
                appError = error
            }
        } catch let error as HealthImportError {
            healthError = error
        } catch {}
    }

    // À l'ouverture des onglets : seulement si le profil dit le consentement actif et si l'autorisation a déjà été
    // demandée (jamais de feuille Santé imposée au lancement). Un échec reste discret : il s'affiche dans App Santé.
    func importAutomatically(session: SessionStore) async {
        guard session.isLoggedIn, session.user?.healthConsentActive == true else { return }
        guard importer.healthKit.isAvailable, case .requested = await importer.healthKit.authorizationState() else { return }
        await importNow(session: session)
    }

    private func adopt(_ profile: UserProfile) {
        guard ownerID != profile.id else { return }
        ownerID = profile.id
        nextStart = nil
        lastSummary = nil
        lastImportAt = nil
        appError = nil
        healthError = nil
    }
}

#if DEBUG
extension HealthImportStore {
    // Store des aperçus SwiftUI : sans session, les Services restent sur les données d'exemple.
    static var preview: HealthImportStore {
        HealthImportStore(importer: HealthImporter(
            healthKit: HealthKitService(),
            importService: HealthImportService(apiClient: .preview),
            consentService: HealthConsentService(apiClient: .preview)
        ))
    }
}
#endif
