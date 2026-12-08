import SwiftUI

// Choisit l'écran selon l'état de la session.
struct RootView: View {
    let environment: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase
    // Créé une fois à l'entrée dans le consentement, et non à chaque évaluation du corps.
    @State private var consentViewModel: ConsentViewModel?

    private var session: SessionStore { environment.session }

    var body: some View {
        content
            .tint(.accentColor)
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await session.refresh() }
            }
            .onChange(of: session.state, initial: true) { _, state in
                updateConsentViewModel(for: state)
            }
    }

    // Un nouveau ViewModel par passage dans le consentement : rien ne reste d'une session à l'autre.
    private func updateConsentViewModel(for state: SessionState) {
        guard case .needsConsent = state else {
            consentViewModel = nil
            return
        }
        if consentViewModel == nil {
            consentViewModel = ConsentViewModel(
                repository: environment.healthConsentRepository,
                session: session
            )
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.state {
        case .launching:
            LaunchView()
        case .launchFailed(let error):
            LaunchFailedView(error: error) {
                Task { await session.retryRestore() }
            }
        case .signedOut(let entry):
            AuthFlowView(environment: environment, entry: entry)
                .id(entry)
        case .needsConsent:
            if let consentViewModel {
                ConsentView(viewModel: consentViewModel)
            } else {
                // Le temps d'une image, avant que onChange crée le ViewModel.
                Color.bgGrouped.ignoresSafeArea()
            }
        case .signedIn:
            MainTabView(environment: environment)
        }
    }
}

// Pendant la vérification du jeton au lancement.
private struct LaunchView: View {
    var body: some View {
        VStack(spacing: Spacing.xl) {
            LogoView(height: 96)
            ProgressView()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bgSurface)
    }
}

// Le profil n'a pas pu être vérifié : API arrêtée ou réseau coupé.
private struct LaunchFailedView: View {
    let error: AppError
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Impossible d'ouvrir ta session", systemImage: "wifi.exclamationmark")
        } description: {
            Text(error.message)
        } actions: {
            Button("Réessayer", action: retry)
                .buttonStyle(.primaryAction)
                .frame(maxWidth: 320)
                .accessibilityIdentifier("launchFailed.retry")
        }
        .background(.bgGrouped)
    }
}

#if DEBUG
#Preview("Welcome") {
    RootView(environment: .preview(sessionState: .signedOut(.welcome)))
}

#Preview("Signed in, dark") {
    RootView(environment: .preview(signedIn: true, sessionState: .signedIn(.sample)))
        .preferredColorScheme(.dark)
}

#Preview("Launch failed") {
    RootView(environment: .preview(sessionState: .launchFailed(.network)))
}
#endif
