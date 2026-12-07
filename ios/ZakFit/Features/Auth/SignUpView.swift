import SwiftUI

// Inscription (Figma 9:64, erreurs 38:417). Aucun jeton n'est renvoyé : on passe à la connexion.
struct SignUpView: View {
    @State private var viewModel: SignUpViewModel
    @State private var legalDocument: LegalDocument?
    @FocusState private var focusedField: SignUpViewModel.Field?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let onRegistered: (String) -> Void

    init(viewModel: SignUpViewModel, onRegistered: @escaping (String) -> Void) {
        self.viewModel = viewModel
        self.onRegistered = onRegistered
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.betweenFields) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Créer un compte")
                        .font(AppFont.largeTitle)
                        .foregroundStyle(.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Quelques infos pour commencer.")
                        .font(AppFont.subheadline)
                        .foregroundStyle(.textSecondary)
                }
                .padding(.bottom, Spacing.xxs)

                nameFields

                LabeledField(
                    "Adresse e-mail",
                    text: $viewModel.email,
                    prompt: "zak@exemple.fr",
                    systemImage: "envelope",
                    errorMessage: viewModel.error(for: .email)?.message,
                    focus: $focusedField,
                    equals: .email
                )
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("signUp.email")

                VStack(alignment: .leading, spacing: Spacing.labelToField) {
                    LabeledField(
                        "Mot de passe",
                        text: $viewModel.password,
                        systemImage: "lock",
                        kind: .secure,
                        errorMessage: viewModel.error(for: .password)?.message,
                        focus: $focusedField,
                        equals: .password
                    )
                    .textContentType(.newPassword)
                    .accessibilityIdentifier("signUp.password")
                    // L'aide laisse la place au message d'erreur, comme dans 38:417.
                    if viewModel.error(for: .password) == nil {
                        Text("8 caractères minimum, dont au moins une lettre et un chiffre.")
                            .font(AppFont.footnote)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                LabeledField(
                    "Confirmation du mot de passe",
                    text: $viewModel.passwordConfirmation,
                    prompt: "Retape ton mot de passe",
                    systemImage: "lock",
                    kind: .secure,
                    errorMessage: viewModel.error(for: .passwordConfirmation)?.message,
                    focus: $focusedField,
                    equals: .passwordConfirmation
                )
                .textContentType(.newPassword)
                .accessibilityIdentifier("signUp.passwordConfirmation")

                Toggle(isOn: $viewModel.isAdult) {
                    // La mention « obligatoire » explique le bouton désactivé (38:433).
                    viewModel.isAdult ? Text("J'ai 18 ans ou plus") : Text("J'ai 18 ans ou plus (obligatoire)")
                }
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("signUp.adult")

                if let submitError = viewModel.submitError {
                    ErrorBanner(error: submitError)
                }

                Button {
                    focusedField = nil
                    Task {
                        if let email = await viewModel.submit() {
                            onRegistered(email)
                        }
                    }
                } label: {
                    if viewModel.isSubmitting {
                        ProgressView()
                    } else {
                        Text("Créer mon compte")
                    }
                }
                .buttonStyle(.primaryAction)
                .disabled(!viewModel.canSubmit)
                .padding(.top, Spacing.xxs)
                .accessibilityIdentifier("signUp.submit")

                Text("En créant un compte, tu acceptes les [conditions d'utilisation](zakfit-legal://terms) et la [politique de confidentialité](zakfit-legal://privacy).")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .tint(.textTint)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.openURL, OpenURLAction { url in
                        legalDocument = LegalDocument(url: url)
                        return legalDocument == nil ? .systemAction : .handled
                    })
                    .accessibilityIdentifier("signUp.legal")
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.xl)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.bgGrouped)
        .navigationBarTitleDisplayMode(.inline)
        .submitLabel(.next)
        .onSubmit { focusNextField() }
        .onChange(of: focusedField) { previous, _ in
            if let previous { viewModel.fieldDidLoseFocus(previous) }
        }
        .sheet(item: $legalDocument) { document in
            LegalSheet(initialDocument: document)
        }
    }

    // Prénom et Nom côte à côte, l'un sous l'autre en très grande taille de texte.
    private var nameFields: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Spacing.betweenFields))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.md))
        return layout {
            LabeledField(
                "Prénom",
                text: $viewModel.firstName,
                errorMessage: viewModel.error(for: .firstName)?.message,
                focus: $focusedField,
                equals: .firstName
            )
            .textContentType(.givenName)
            .accessibilityIdentifier("signUp.firstName")
            LabeledField(
                "Nom",
                text: $viewModel.lastName,
                errorMessage: viewModel.error(for: .lastName)?.message,
                focus: $focusedField,
                equals: .lastName
            )
            .textContentType(.familyName)
            .accessibilityIdentifier("signUp.lastName")
        }
    }

    private func focusNextField() {
        focusedField = switch focusedField {
        case .firstName: .lastName
        case .lastName: .email
        case .email: .password
        case .password: .passwordConfirmation
        case .passwordConfirmation, nil: nil
        }
    }
}

#if DEBUG
#Preview("Sign up, light") {
    NavigationStack {
        SignUpView(viewModel: SignUpViewModel(authRepository: FakeAuthRepository())) { _ in }
    }
}

#Preview("Sign up, dark") {
    NavigationStack {
        SignUpView(viewModel: SignUpViewModel(authRepository: FakeAuthRepository())) { _ in }
    }
    .preferredColorScheme(.dark)
}
#endif
