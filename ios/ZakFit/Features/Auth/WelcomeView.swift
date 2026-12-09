import SwiftUI

// Accueil du premier lancement (Figma 9:2).
struct WelcomeView: View {
    let onCreateAccount: () -> Void
    let onLogIn: () -> Void
    // Visite sans compte (cas « Découvrir l'app ») : lien discret, sous les deux boutons.
    let onDiscover: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // Hauteur de l'écran (ou de la fenêtre) et des boutons, relues à chaque changement de taille.
    @State private var availableHeight: CGFloat = 0
    @State private var actionsHeight: CGFloat = 0

    nonisolated static let maximumBarShare = ActionBarPlacement.maximumBarShare

    nonisolated static func actionsScrollWithContent(
        isAccessibilitySize: Bool,
        availableHeight: CGFloat,
        actionsHeight: CGFloat
    ) -> Bool {
        ActionBarPlacement.scrollsWithContent(
            isAccessibilitySize: isAccessibilitySize,
            availableHeight: availableHeight,
            actionsHeight: actionsHeight
        )
    }

    private var actionsScrollWithContent: Bool {
        Self.actionsScrollWithContent(
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            availableHeight: availableHeight,
            actionsHeight: actionsHeight
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.xxl) {
                LogoView(height: 120)
                    .padding(.top, Spacing.xxxl)

                VStack(alignment: .leading, spacing: Spacing.lg) {
                    WelcomeFeatureRow(
                        pictogram: .meal,
                        title: "Tes repas, simplement",
                        detail: "Plus de 300 aliments de la base CIQUAL et tes favoris."
                    )
                    WelcomeFeatureRow(
                        pictogram: .activity,
                        title: "Tes activités",
                        detail: "Saisis tes séances, ou importe-les depuis l'app Santé."
                    )
                    WelcomeFeatureRow(
                        pictogram: .goal,
                        title: "Un objectif à ta mesure",
                        detail: "Calculé selon ton profil, ou fixé par toi."
                    )
                }

                if actionsScrollWithContent {
                    actions
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.xl)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) {
            if !actionsScrollWithContent {
                actions
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.bottom, Spacing.xs)
                    .frame(maxWidth: 560)
            }
        }
        .background {
            // Halo orange du haut de l'écran (9:3).
            LinearGradient(
                colors: [.accentSoft, .bgSurface],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.4)
            )
            .ignoresSafeArea()
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
        // Taille de tout l'écran, qui ne dépend pas de la place des boutons : pas d'aller-retour.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { availableHeight = $0 }
    }

    private var actions: some View {
        VStack(spacing: Spacing.xs) {
            Button("Créer un compte", action: onCreateAccount)
                .buttonStyle(.primaryAction)
                .accessibilityIdentifier("welcome.createAccount")
            Button("J'ai déjà un compte", action: onLogIn)
                .buttonStyle(.textAction)
                .accessibilityIdentifier("welcome.logIn")
            // Plus petit et en gris : l'inscription reste l'action principale.
            Button(action: onDiscover) {
                Text("Découvrir l'app sans compte", comment: "Accueil : lien discret vers la visite avec des données d'exemple, sous « J'ai déjà un compte ».")
                    .font(AppFont.subheadline)
                    .foregroundStyle(.textSecondary)
                    .underline()
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Spacing.xs)
                    .frame(minHeight: Metrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("welcome.discover")
        }
        // Même largeur dans la barre et dans le défilement : la hauteur ne change pas en passant de l'un à l'autre.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionsHeight = $0 }
    }
}

private struct WelcomeFeatureRow: View {
    let pictogram: Pictogram
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    @ScaledMetric(relativeTo: .headline) private var tileSize: CGFloat = 44

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.md) {
            PictogramView(pictogram, size: tileSize)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                Text(detail)
                    .font(AppFont.subheadline)
                    .foregroundStyle(.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Welcome, light") {
    NavigationStack {
        WelcomeView(onCreateAccount: {}, onLogIn: {}, onDiscover: {})
    }
}

#Preview("Welcome, dark") {
    NavigationStack {
        WelcomeView(onCreateAccount: {}, onLogIn: {}, onDiscover: {})
    }
    .preferredColorScheme(.dark)
}
