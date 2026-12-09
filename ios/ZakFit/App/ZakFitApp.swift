import SwiftUI

@main
struct ZakFitApp: App {
    private let environment: AppEnvironment
    // Faux si la purge du premier lancement a échoué : le jeton trouvé ne sera pas utilisé.
    private let trustsStoredToken: Bool

    init() {
        #if DEBUG
        if let environment = Self.uiTestEnvironment() {
            self.environment = environment
            trustsStoredToken = true
            return
        }
        #endif
        let environment = AppEnvironment.live()
        // Avant toute lecture du jeton : efface celui d'une installation précédente.
        do {
            try environment.purgeTokenAfterInstall()
            trustsStoredToken = true
        } catch {
            trustsStoredToken = false
        }
        #if DEBUG
        Self.resetSessionIfAsked(environment)
        #endif
        self.environment = environment
    }

    var body: some Scene {
        WindowGroup {
            RootView(environment: environment)
                .task {
                    await environment.session.restore(trustStoredToken: trustsStoredToken)
                }
        }
    }
}

#if DEBUG
// Arguments de lancement réservés aux tests d'interface et aux captures, absents du build Release.
enum UITestLaunchArgument {
    // Efface le jeton au démarrage : l'app part sans session (accueil).
    static let resetSession = "-ZakFitUITestsResetSession"
    // Faux dépôts en mémoire et session ouverte avec consentement : la barre d'onglets, sans API.
    static let fakeSignedInSession = "-ZakFitUITestsFakeSignedInSession"
    // Même session, sans consentement ni objectif : l'écran de consentement, sans API.
    static let fakeConsentPendingSession = "-ZakFitUITestsFakeConsentPendingSession"
    // Mêmes faux (consentement donné), sans session : l'accueil, puis une connexion par FakeAuthRepository, sans API.
    static let fakeSignedOutSession = "-ZakFitUITestsFakeSignedOutSession"
}

extension ZakFitApp {
    private static func resetSessionIfAsked(_ environment: AppEnvironment) {
        guard CommandLine.arguments.contains(UITestLaunchArgument.resetSession) else { return }
        try? environment.tokenStore.deleteToken()
    }

    @MainActor
    private static func uiTestEnvironment() -> AppEnvironment? {
        let arguments = CommandLine.arguments
        let consentPending = arguments.contains(UITestLaunchArgument.fakeConsentPendingSession)
        let signedOut = arguments.contains(UITestLaunchArgument.fakeSignedOutSession)
        guard consentPending || signedOut || arguments.contains(UITestLaunchArgument.fakeSignedInSession) else { return nil }
        let sample = UserProfile.sample
        let profile = UserProfile(
            id: sample.id,
            firstName: sample.firstName,
            lastName: sample.lastName,
            email: sample.email,
            role: sample.role,
            status: sample.status,
            timeZone: sample.timeZone,
            healthConsentActive: !consentPending,
            calorieGoalDefined: false
        )
        return .preview(profile: profile, signedIn: !signedOut)
    }
}
#endif
