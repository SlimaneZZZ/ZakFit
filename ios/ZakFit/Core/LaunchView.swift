import SwiftUI

// Pendant la vérification du jeton au lancement.
struct LaunchView: View {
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
struct LaunchFailedView: View {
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
#Preview("Launch") {
    LaunchView()
}

#Preview("Launch failed") {
    LaunchFailedView(error: .network) {}
}
#endif
