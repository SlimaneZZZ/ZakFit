import SwiftUI

// Suppression du compte (Figma 40:1157) : « C'est définitif », la liste des données, la note sur Santé,
// le mot de passe, puis « Supprimer définitivement mon compte » ou « Annuler ».
struct DeleteAccountView: View {
    @State private var viewModel: DeleteAccountViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool?

    init(viewModel: DeleteAccountViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                Label("C'est définitif", systemImage: "exclamationmark.triangle.fill")
                    .font(AppFont.title1)
                    .foregroundStyle(.statusDangerText)
                    .accessibilityAddTraits(.isHeader)
                ListCard(
                    title: Text("Tout est effacé"),
                    systemImage: "trash",
                    tint: .statusDangerText,
                    items: [
                        Text("Ton compte et ton profil"),
                        Text("Tes repas, tes favoris et tes aliments"),
                        Text("Tes séances, tes pesées et tes objectifs"),
                        Text("Ton accord santé et tes réglages"),
                    ]
                )
                Label("Ce qui est dans l'app Santé n'est pas touché.", systemImage: "heart")
                    .font(AppFont.subheadline)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                LabeledField(
                    "Confirme avec ton mot de passe",
                    text: $viewModel.password,
                    systemImage: "lock",
                    kind: .secure,
                    errorMessage: viewModel.passwordError,
                    focus: $focused,
                    equals: true
                )
                .textContentType(.password)
                .accessibilityIdentifier("deleteAccount.password")

                if let error = viewModel.error {
                    ErrorBanner(error: error)
                }

                Button {
                    focused = nil
                    Task { await viewModel.delete() }
                } label: {
                    if viewModel.isDeleting { ProgressView() } else { Text("Supprimer définitivement mon compte") }
                }
                .buttonStyle(.destructiveAction)
                .disabled(!viewModel.canDelete)
                .accessibilityIdentifier("deleteAccount.confirm")

                Button("Annuler") { dismiss() }
                    .buttonStyle(.textAction)
                    .frame(maxWidth: .infinity)
                    .disabled(viewModel.isDeleting)
                    .accessibilityIdentifier("deleteAccount.cancel")
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.bgGrouped)
        .navigationTitle("Supprimer mon compte")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// Compte et mot de passe (pas de maquette, décision Q5) : sobre, avec les champs du composant 6:40.
struct AccountFormView: View {
    @State private var viewModel: AccountFormViewModel
    @FocusState private var focus: AccountFormViewModel.Field?

    init(viewModel: AccountFormViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                if let message = viewModel.savedMessage {
                    Label { Text(message) } icon: { Image(systemName: "checkmark.circle.fill") }
                        .font(AppFont.footnote)
                        .foregroundStyle(.statusSuccessText)
                        .padding(Spacing.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.statusSuccessSoft, in: .rect(cornerRadius: Radius.banner, style: .continuous))
                        .accessibilityIdentifier("account.saved")
                }

                VStack(alignment: .leading, spacing: Spacing.betweenFields) {
                    Text("Ton compte")
                        .font(AppFont.headline)
                        .foregroundStyle(.textPrimary)
                    LabeledField("Prénom", text: $viewModel.firstName, errorMessage: viewModel.fieldErrors[.firstName], focus: $focus, equals: .firstName)
                        .textContentType(.givenName)
                        .accessibilityIdentifier("account.firstName")
                    LabeledField("Nom", text: $viewModel.lastName, errorMessage: viewModel.fieldErrors[.lastName], focus: $focus, equals: .lastName)
                        .textContentType(.familyName)
                        .accessibilityIdentifier("account.lastName")
                    LabeledField("Adresse e-mail", text: $viewModel.email, systemImage: "envelope", errorMessage: viewModel.fieldErrors[.email], focus: $focus, equals: .email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("account.email")
                    if let error = viewModel.error {
                        ErrorBanner(error: error)
                    }
                    Button("Enregistrer") {
                        focus = nil
                        Task { await viewModel.saveProfile() }
                    }
                    .buttonStyle(.primaryAction)
                    .disabled(!viewModel.canSaveProfile)
                    .accessibilityIdentifier("account.save")
                }

                VStack(alignment: .leading, spacing: Spacing.betweenFields) {
                    Text("Mot de passe")
                        .font(AppFont.headline)
                        .foregroundStyle(.textPrimary)
                    LabeledField("Mot de passe actuel", text: $viewModel.currentPassword, systemImage: "lock", kind: .secure,
                                 errorMessage: viewModel.fieldErrors[.currentPassword], focus: $focus, equals: .currentPassword)
                        .textContentType(.password)
                        .accessibilityIdentifier("account.currentPassword")
                    LabeledField("Nouveau mot de passe", text: $viewModel.newPassword, systemImage: "lock", kind: .secure,
                                 errorMessage: viewModel.fieldErrors[.newPassword], focus: $focus, equals: .newPassword)
                        .textContentType(.newPassword)
                        .accessibilityIdentifier("account.newPassword")
                    LabeledField("Confirmation", text: $viewModel.confirmation, systemImage: "lock", kind: .secure,
                                 errorMessage: viewModel.fieldErrors[.confirmation], focus: $focus, equals: .confirmation)
                        .textContentType(.newPassword)
                        .accessibilityIdentifier("account.confirmation")
                    if let error = viewModel.passwordError {
                        ErrorBanner(error: error)
                    }
                    Button("Changer le mot de passe") {
                        focus = nil
                        Task { await viewModel.changePassword() }
                    }
                    .buttonStyle(.secondaryAction)
                    .disabled(!viewModel.canChangePassword)
                    .accessibilityIdentifier("account.changePassword")
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.bgGrouped)
        .navigationTitle("Compte et mot de passe")
    }
}

#if DEBUG
#Preview("Delete account") {
    let environment = AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample))
    NavigationStack {
        DeleteAccountView(viewModel: DeleteAccountViewModel(repository: environment.profileRepository, session: environment.session))
    }
}

#Preview("Account") {
    let environment = AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample))
    NavigationStack {
        AccountFormView(viewModel: AccountFormViewModel(repository: environment.profileRepository, session: environment.session))
    }
}
#endif
