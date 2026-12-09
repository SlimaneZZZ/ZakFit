import SwiftUI

// Écran « App Santé » des réglages (pas de maquette : sobre et natif). On y arrive par la ligne « App Santé »
// de l'écran Objectifs (28:696). Il montre l'état de Santé, le bouton d'autorisation, « Importer maintenant »
// et le dernier bilan, avec le nombre de séances écartées (RG33).
struct HealthSettingsView: View {
    @State private var viewModel: HealthSettingsViewModel

    init(environment: AppEnvironment) {
        _viewModel = State(initialValue: HealthSettingsViewModel(environment: environment))
    }

    init(viewModel: HealthSettingsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    private var store: HealthImportStore { viewModel.importStore }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                statusCard
                importCard
                if let summary = store.lastSummary {
                    resultCard(summary)
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(.bgGrouped)
        .navigationTitle("App Santé")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
    }

    // MARK: - État

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("État")
                .font(AppFont.headline)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)

            StatusRow(label: "App Santé", value: availabilityText, isPositive: viewModel.isAvailable)
                .accessibilityIdentifier("health.status.available")
            StatusRow(label: "Accord santé", value: consentText, isPositive: viewModel.consentActive)
                .accessibilityIdentifier("health.status.consent")
            if viewModel.isAvailable, viewModel.consentActive {
                StatusRow(label: "Autorisation", value: authorizationText, isPositive: isRequested)
                    .accessibilityIdentifier("health.status.authorization")
                if case .requested(let canWriteWorkouts, let canWriteWeight) = viewModel.authorization {
                    StatusRow(label: "Écriture des séances", value: writeText(canWriteWorkouts), isPositive: canWriteWorkouts)
                    StatusRow(label: "Écriture des pesées", value: writeText(canWriteWeight), isPositive: canWriteWeight)
                }
            }

            if !viewModel.consentActive {
                Text("Sans accord santé, ZakFit ne lit rien dans Santé et n'y écrit rien.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if viewModel.authorization == .notRequested {
                Text("Santé te demandera, type par type, ce que ZakFit peut lire et écrire : séances, poids et énergie active.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Autoriser l'accès à Santé") {
                    Task { await viewModel.requestAuthorization() }
                }
                .buttonStyle(.primaryAction)
                .disabled(!viewModel.canRequestAuthorization)
                .accessibilityIdentifier("health.authorize")
            } else if isRequested {
                Text("Pour changer ce que ZakFit peut lire ou écrire, ouvre Réglages, puis Santé, puis Accès aux données.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if viewModel.authorizationFailed {
                ErrorBanner(LocalizedStringResource("La demande d'autorisation à Santé a échoué. Réessaie plus tard.", comment: "App Santé : requestAuthorization a échoué."))
            }
        }
        .card()
    }

    private var isRequested: Bool {
        if case .requested = viewModel.authorization { return true }
        return false
    }

    private var availabilityText: LocalizedStringResource {
        viewModel.isAvailable
            ? LocalizedStringResource("Disponible", comment: "App Santé : HealthKit existe sur l'appareil.")
            : LocalizedStringResource("Indisponible sur cet appareil", comment: "App Santé : HealthKit absent.")
    }

    private var consentText: LocalizedStringResource {
        viewModel.consentActive
            ? LocalizedStringResource("Accordé", comment: "App Santé : le consentement santé est actif.")
            : LocalizedStringResource("Non accordé", comment: "App Santé : pas de consentement santé actif.")
    }

    private var authorizationText: LocalizedStringResource {
        switch viewModel.authorization {
        case .requested:
            LocalizedStringResource("Demandée", comment: "App Santé : la feuille d'autorisation de Santé a déjà été montrée.")
        case .notRequested:
            LocalizedStringResource("Pas encore demandée", comment: "App Santé : la feuille d'autorisation n'a jamais été montrée.")
        case .unavailable, nil:
            LocalizedStringResource("Inconnue", comment: "App Santé : état de l'autorisation pas encore lu.")
        }
    }

    private func writeText(_ allowed: Bool) -> LocalizedStringResource {
        allowed
            ? LocalizedStringResource("Autorisée", comment: "App Santé : ZakFit peut écrire ce type dans Santé.")
            : LocalizedStringResource("Refusée", comment: "App Santé : ZakFit ne peut pas écrire ce type dans Santé.")
    }

    // MARK: - Import

    private var importCard: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("Import")
                .font(AppFont.headline)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("ZakFit copie sur son serveur tes séances, tes pesées et ton énergie active des 30 derniers jours, puis les nouveautés à chaque ouverture. Ce que ZakFit a écrit dans Santé n'est pas relu.")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                Task { await viewModel.importNow() }
            } label: {
                HStack(spacing: Spacing.xs) {
                    if store.isImporting {
                        ProgressView()
                    }
                    if store.isImporting {
                        Text("Import en cours…")
                    } else {
                        Text("Importer maintenant")
                    }
                }
            }
            .buttonStyle(.secondaryAction)
            .disabled(!viewModel.canImport)
            .accessibilityIdentifier("health.importNow")

            if let error = store.appError {
                Group {
                    if let message = Self.importErrorMessage(error) {
                        ErrorBanner(message)
                    } else {
                        ErrorBanner(error: error)
                    }
                }
                .accessibilityIdentifier("health.importError")
            } else if let error = store.healthError {
                ErrorBanner(error.message)
                    .accessibilityIdentifier("health.importError")
            }
        }
        .card()
    }

    // Lot refusé par l'API (413, 400, 5xx…) : un texte propre à l'import plutôt que l'erreur générique du serveur
    // (relecture du lot C, C2). Les autres erreurs (réseau, accord retiré, trop de requêtes) gardent le leur.
    static func importErrorMessage(_ error: AppError) -> LocalizedStringResource? {
        switch error {
        case .server, .validation:
            LocalizedStringResource("L'import n'a pas abouti. Rien n'est perdu : réessaie.", comment: "App Santé : un lot de l'import a été refusé par le serveur ; rien n'est perdu, l'import peut être relancé.")
        default:
            nil
        }
    }

    // MARK: - Dernier bilan

    private func resultCard(_ summary: HealthImportSummary) -> some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("Dernier import")
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let date = store.lastImportAt {
                    Text(date, format: .dateTime.day().month(.wide).hour().minute())
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                }
            }

            CountGroup(title: "Séances", identifier: "workouts", rows: [
                ("Importées", summary.workouts.imported),
                ("Déjà là", summary.workouts.skippedDuplicates),
                ("Ignorées", summary.workouts.skippedIgnored),
                ("Écrites par ZakFit", summary.workouts.skippedOwnSource),
                ("Non reconnues", summary.workouts.skippedUnmapped),
                ("Refusées", summary.workouts.rejected.count),
            ])
            if summary.workouts.skippedUnmapped > 0 {
                Text("Séances de Santé sans équivalent dans ZakFit, écartées : \(summary.workouts.skippedUnmapped)", comment: "Bilan de l'import : nombre de séances d'un type non reconnu (RG33).")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("health.result.unmappedNote")
            }

            Divider()
            CountGroup(title: "Pesées", identifier: "weighIns", rows: [
                ("Importées", summary.weighIns.imported),
                ("Mises à jour", summary.weighIns.updated),
                ("Déjà là", summary.weighIns.skippedDuplicates),
                ("Ignorées", summary.weighIns.skippedIgnored),
                ("Saisie du jour gardée", summary.weighIns.skippedManualSameDay),
                ("Écrites par ZakFit", summary.weighIns.skippedOwnSource),
                ("Refusées", summary.weighIns.rejected.count),
            ])

            Divider()
            CountGroup(title: "Énergie active", identifier: "activeEnergy", rows: [
                ("Jours ajoutés", summary.activeEnergy.imported),
                ("Jours mis à jour", summary.activeEnergy.updated),
                ("Refusés", summary.activeEnergy.rejected.count),
            ])
            Text("L'énergie active s'affiche à part : elle n'entre pas dans les calories brûlées des séances.")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
        .accessibilityIdentifier("health.result")
    }
}

// Ligne « libellé : valeur » de l'état. La couleur double le texte, qui dit seul l'état.
// Aux tailles d'accessibilité, la valeur passe sous le libellé pour ne pas couper les mots.
private struct StatusRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let label: LocalizedStringKey
    let value: LocalizedStringResource
    let isPositive: Bool

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.sm))
        layout {
            Text(label)
                .font(AppFont.body)
                .foregroundStyle(.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Label {
                Text(value)
            } icon: {
                Image(systemName: isPositive ? "checkmark.circle.fill" : "minus.circle")
            }
            .font(AppFont.subheadline)
            .foregroundStyle(isPositive ? AnyShapeStyle(.tint) : AnyShapeStyle(.textSecondary))
            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
        }
        .frame(minHeight: Metrics.minTapTarget)
        .accessibilityElement(children: .combine)
    }
}

// Compteurs d'un type de données.
private struct CountGroup: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: LocalizedStringKey
    let identifier: String
    let rows: [(LocalizedStringKey, Int)]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(AppFont.subheadlineEmphasized)
                .foregroundStyle(.textPrimary)
            ForEach(rows.indices, id: \.self) { index in
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                layout {
                    Text(rows[index].0)
                        .foregroundStyle(.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(rows[index].1, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.textPrimary)
                }
                .font(AppFont.subheadline)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("health.result.\(identifier).\(index)")
            }
        }
    }
}

#if DEBUG
extension UserProfile {
    // Compte d'aperçu avec le consentement santé actif.
    static let previewWithConsent = UserProfile(
        id: sample.id,
        firstName: sample.firstName,
        lastName: sample.lastName,
        email: sample.email,
        role: sample.role,
        status: sample.status,
        timeZone: sample.timeZone,
        healthConsentActive: true,
        calorieGoalDefined: true
    )
}

#Preview("Health settings, light") {
    NavigationStack {
        HealthSettingsView(environment: .preview(profile: .previewWithConsent, signedIn: true, sessionState: .signedIn(.previewWithConsent)))
    }
}

#Preview("Health settings, dark") {
    NavigationStack {
        HealthSettingsView(environment: .preview(profile: .previewWithConsent, signedIn: true, sessionState: .signedIn(.previewWithConsent)))
    }
    .preferredColorScheme(.dark)
}

#Preview("Health settings, no consent") {
    NavigationStack {
        HealthSettingsView(environment: .preview(signedIn: true, sessionState: .signedIn(.sample)))
    }
}
#endif
