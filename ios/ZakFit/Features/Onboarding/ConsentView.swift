import SwiftUI

// Consentement santé, étape 1 du questionnaire (Figma 20:126). Le socle s'arrête là :
// les trois choix mènent aux onglets.
struct ConsentView: View {
    @State private var viewModel: ConsentViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // Hauteur de l'écran et des boutons, relues à chaque changement de taille (Duo plié ou déplié).
    @State private var availableHeight: CGFloat = 0
    @State private var actionsHeight: CGFloat = 0

    init(viewModel: ConsentViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                header

                Text("Pour calculer ton objectif, ZakFit a besoin de quelques informations. Certaines sont des données de santé : on te demande ton accord avant de les enregistrer.")
                    .font(AppFont.body)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: Spacing.sm) {
                    Text("Ce qu'on enregistre")
                        .font(AppFont.headline)
                        .foregroundStyle(.textPrimary)
                    ConsentItemRow(systemImage: "calendar", text: "Année de naissance et sexe, pour le calcul seulement")
                    ConsentItemRow(systemImage: "scalemass", text: "Taille, poids, niveau d'activité et orientation")
                    ConsentItemRow(systemImage: "leaf", text: "Régimes et allergènes")
                    ConsentItemRow(systemImage: "heart", text: "Séances importées de Santé, si tu l'autorises")
                }
                .card()

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Ce qu'on en fait")
                        .font(AppFont.headline)
                        .foregroundStyle(.textPrimary)
                    // Phrase ajoutée à la maquette (03-reponses, décision de Slimane).
                    Text("Les données lues dans Santé sont copiées sur le serveur ZakFit.")
                    Text("Rien n'est vendu ni partagé. Sans ton nom, tes données comptent dans des statistiques globales, par groupes d'au moins 5 personnes. Tu peux retirer ton accord à tout moment dans les réglages : les données concernées sont alors effacées.")
                }
                .font(AppFont.subheadline)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .card()

                MedicalNotice()

                if let error = viewModel.error {
                    ErrorBanner(error: error)
                }

                if actionsScrollWithContent {
                    actions
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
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
        .background(.bgGrouped)
        // Taille de tout l'écran, qui ne dépend pas de la place des boutons : pas d'aller-retour.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { availableHeight = $0 }
    }

    private var actionsScrollWithContent: Bool {
        ActionBarPlacement.scrollsWithContent(
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            availableHeight: availableHeight,
            actionsHeight: actionsHeight
        )
    }

    private var actions: some View {
        VStack(spacing: Spacing.xs) {
            Button {
                Task { await viewModel.accept() }
            } label: {
                if viewModel.isSubmitting {
                    ProgressView()
                } else {
                    Text("J'accepte")
                }
            }
            .buttonStyle(.primaryAction)
            .disabled(viewModel.isSubmitting)
            .accessibilityIdentifier("consent.accept")

            Button("Continuer sans, je fixerai mon objectif") { viewModel.skip() }
                .buttonStyle(.textAction)
                .disabled(viewModel.isSubmitting)
                .accessibilityIdentifier("consent.skip")
        }
        // Même largeur dans la barre et dans le défilement : la hauteur ne change pas en passant de l'un à l'autre.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionsHeight = $0 }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            HStack(spacing: Spacing.md) {
                StepIndicator(current: 1, total: 6)
                Button("Plus tard") { viewModel.skip() }
                    .buttonStyle(.textAction)
                    .disabled(viewModel.isSubmitting)
                    .accessibilityIdentifier("consent.later")
            }
            HStack(alignment: .center, spacing: Spacing.sm) {
                Image(systemName: "checkmark.shield")
                    .font(.title3)
                    .foregroundStyle(.accentStrong)
                    .frame(width: 44, height: 44)
                    .background(.accentSoft, in: .rect(cornerRadius: Radius.iconTile, style: .continuous))
                    .accessibilityHidden(true)
                Text("Tes données de santé")
                    .font(AppFont.title1)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }
}

private struct ConsentItemRow: View {
    let systemImage: String
    let text: LocalizedStringKey

    var body: some View {
        Label {
            Text(text)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(.accentStrong)
        }
        .font(AppFont.body)
    }
}

// Barre d'étapes du questionnaire (20:140).
private struct StepIndicator: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...total, id: \.self) { step in
                Capsule()
                    .fill(step <= current ? Color.accentDefault : Color.fillSecondary)
                    .frame(height: 4)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel(Text("Étape \(current) sur \(total)", comment: "Barre d'étapes du questionnaire de démarrage."))
    }
}

#if DEBUG
#Preview("Consent, light") {
    let environment = AppEnvironment.preview(signedIn: true, sessionState: .needsConsent(.sample))
    ConsentView(viewModel: ConsentViewModel(repository: environment.healthConsentRepository, session: environment.session))
}

#Preview("Consent, dark") {
    let environment = AppEnvironment.preview(signedIn: true, sessionState: .needsConsent(.sample))
    ConsentView(viewModel: ConsentViewModel(repository: environment.healthConsentRepository, session: environment.session))
        .preferredColorScheme(.dark)
}
#endif
