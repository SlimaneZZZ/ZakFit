import SwiftUI

// Bandeau d'erreur des écrans Figma (38:393), par exemple le message RG04 de la connexion.
struct ErrorBanner: View {
    private let message: Text
    private let spokenMessage: String

    init(_ message: LocalizedStringResource) {
        self.message = Text(withoutLinks: message)
        spokenMessage = String(localized: message)
    }

    // Texte déjà rédigé par l'API (raison d'un compte bloqué ou suspendu).
    init(verbatim message: String) {
        self.message = Text(verbatim: message)
        spokenMessage = message
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .accessibilityHidden(true)
            message
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(AppFont.subheadlineEmphasized)
        .foregroundStyle(.statusDangerText)
        .padding(.horizontal, 14)
        .padding(.vertical, Spacing.sm)
        .background(.statusDangerSoft, in: .rect(cornerRadius: Radius.banner, style: .continuous))
        .accessibilityElement(children: .combine)
        // Le bandeau apparaît après une action : VoiceOver le lit sans que le focus s'y déplace.
        .onAppear { announce() }
        .onChange(of: spokenMessage) { announce() }
    }

    private func announce() {
        AccessibilityNotification.Announcement(spokenMessage).post()
    }
}

#Preview("Error banner, light") {
    ErrorBannerPreview()
        .preferredColorScheme(.light)
}

#Preview("Error banner, dark") {
    ErrorBannerPreview()
        .preferredColorScheme(.dark)
}

private struct ErrorBannerPreview: View {
    var body: some View {
        VStack(spacing: Spacing.md) {
            ErrorBanner(verbatim: "Email ou mot de passe incorrect")
            ErrorBanner(verbatim: "Compte bloqué jusqu'au 12/12/2026.")
        }
        .padding(Spacing.screenMargin)
        .frame(maxHeight: .infinity)
        .background(.bgGrouped)
    }
}
