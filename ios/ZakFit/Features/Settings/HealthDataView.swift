import SwiftUI

// Données de santé (Figma 40:1094) : date et version de l'accord, ce qui est effacé tout de suite
// et ce qui est gardé (RG11), bouton rouge « Retirer mon accord » avec confirmation.
struct HealthDataView: View {
    @State private var viewModel: HealthDataViewModel
    @State private var confirmsWithdrawal = false

    init(viewModel: HealthDataViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                switch viewModel.state {
                case .idle, .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                case .failed(let error):
                    ErrorBanner(error: error)
                    Button("Réessayer") { Task { await viewModel.load() } }
                        .buttonStyle(.secondaryAction)
                case .loaded(let consent):
                    if let error = viewModel.error {
                        ErrorBanner(error: error)
                    }
                    if let consent {
                        activeContent(consent)
                    } else {
                        inactiveContent
                    }
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(.bgGrouped)
        .navigationTitle("Données de santé")
        .task { await viewModel.load() }
        .alert(Text("Retirer ton accord ?"), isPresented: $confirmsWithdrawal) {
            Button("Annuler", role: .cancel) {}
            Button("Retirer mon accord", role: .destructive) {
                Task { await viewModel.withdraw() }
            }
            .accessibilityIdentifier("healthData.confirmWithdraw")
        } message: {
            Text("Tes données de santé sont effacées tout de suite. Ton objectif passe en saisi.")
        }
    }

    @ViewBuilder
    private func activeContent(_ consent: HealthConsent) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Label { Text("Accord donné") } icon: { ScaledPictogramView(.consent, size: 26, relativeTo: .headline) }
                .font(AppFont.headline)
                .foregroundStyle(.statusSuccessText)
            Text("Le \(consent.grantedAt.formatted(date: .long, time: .omitted)), texte \(consent.textVersion)", comment: "Date et version de l'accord santé.")
                .font(AppFont.subheadline)
                .foregroundStyle(.textSecondary)
        }
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("healthData.active")

        ListCard(
            title: Text("Effacé tout de suite"),
            systemImage: "trash",
            tint: .statusDangerText,
            items: [
                Text("Profil de santé : année, sexe, taille, niveau, orientation, régime et allergènes"),
                Text("Toutes tes pesées"),
                Text("Les séances importées de Santé et l'énergie active"),
                Text("Les calories estimées de tes séances"),
            ]
        )
        ListCard(
            title: Text("Gardé"),
            pictogram: .archive,
            tint: .textSecondary,
            items: [
                Text("Ton compte, tes repas et tes séances saisies"),
                Text("Ton objectif calorique, qui passe en saisi à sa valeur du jour"),
                Text("Ce qui est dans l'app Santé n'est pas touché"),
            ]
        )

        Button {
            confirmsWithdrawal = true
        } label: {
            if viewModel.isSubmitting { ProgressView() } else { Text("Retirer mon accord") }
        }
        .buttonStyle(.destructiveAction)
        .disabled(viewModel.isSubmitting)
        .accessibilityIdentifier("healthData.withdraw")
    }

    @ViewBuilder
    private var inactiveContent: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Label(viewModel.didWithdraw ? "Accord retiré" : "Pas d'accord en cours", systemImage: "shield.slash")
                .font(AppFont.headline)
                .foregroundStyle(.textPrimary)
            Text("ZakFit n'enregistre aucune donnée de santé. Ton objectif se saisit à la main et les calories de tes séances ne sont pas estimées.")
                .font(AppFont.subheadline)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("healthData.inactive")

        Button {
            Task { await viewModel.grant() }
        } label: {
            if viewModel.isSubmitting { ProgressView() } else { Text("Donner mon accord") }
        }
        .buttonStyle(.secondaryAction)
        .disabled(viewModel.isSubmitting)
        .accessibilityIdentifier("healthData.grant")
        MedicalNotice()
    }
}

// Carte titrée avec une liste à puces.
struct ListCard: View {
    private enum Icon {
        case pictogram(Pictogram)
        case symbol(String)
    }

    let title: Text
    private let icon: Icon
    let tint: Color
    let items: [Text]

    // Carte illustrée par un pictogramme (« Gardé »).
    init(title: Text, pictogram: Pictogram, tint: Color, items: [Text]) {
        self.title = title
        self.icon = .pictogram(pictogram)
        self.tint = tint
        self.items = items
    }

    // Carte d'action (« Effacé ») : la poubelle reste un SF Symbol, teinté comme le titre.
    init(title: Text, systemImage: String, tint: Color, items: [Text]) {
        self.title = title
        self.icon = .symbol(systemImage)
        self.tint = tint
        self.items = items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Label {
                title
            } icon: {
                switch icon {
                case .pictogram(let pictogram):
                    ScaledPictogramView(pictogram, size: 26, relativeTo: .headline)
                case .symbol(let systemImage):
                    Image(systemName: systemImage)
                }
            }
                .font(AppFont.headline)
                .foregroundStyle(tint)
            ForEach(items.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                    Text(verbatim: "•").accessibilityHidden(true)
                    items[index].fixedSize(horizontal: false, vertical: true)
                }
                .font(AppFont.subheadline)
                .foregroundStyle(.textPrimary)
            }
        }
        .card()
    }
}

#if DEBUG
#Preview("Health data") {
    let profile = UserProfile.sample.replacing(healthConsentActive: true)
    let environment = AppEnvironment.preview(profile: profile, signedIn: true, sessionState: .signedIn(profile))
    NavigationStack {
        HealthDataView(viewModel: HealthDataViewModel(repository: environment.healthConsentRepository, session: environment.session))
    }
}
#endif
