import SwiftUI

// Connexion (Figma 9:166, erreur 38:365).
struct LogInView: View {
    @State private var viewModel: LogInViewModel
    @FocusState private var focusedField: LogInViewModel.Field?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let onCreateAccount: () -> Void

    init(viewModel: LogInViewModel, onCreateAccount: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onCreateAccount = onCreateAccount
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.betweenFields) {
                LogoView(height: 80)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, Spacing.md)

                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Content de te revoir")
                        .font(AppFont.title1)
                        .foregroundStyle(.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Connecte-toi pour retrouver tes données sur tous tes appareils.")
                        .font(AppFont.subheadline)
                        .foregroundStyle(.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let banner = viewModel.banner {
                    ErrorBanner(error: banner)
                        .accessibilityIdentifier("logIn.banner")
                }

                LabeledField(
                    "Adresse e-mail",
                    text: $viewModel.email,
                    prompt: "zak@exemple.fr",
                    systemImage: "envelope",
                    focus: $focusedField,
                    equals: .email
                )
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .accessibilityIdentifier("logIn.email")

                LabeledField(
                    "Mot de passe",
                    text: $viewModel.password,
                    systemImage: "lock",
                    kind: .secure,
                    focus: $focusedField,
                    equals: .password
                )
                .textContentType(.password)
                .submitLabel(.go)
                .accessibilityIdentifier("logIn.password")

                Button {
                    focusedField = nil
                    Task { await viewModel.submit() }
                } label: {
                    if viewModel.isSubmitting {
                        ProgressView()
                    } else {
                        Text("Se connecter")
                    }
                }
                .buttonStyle(.primaryAction)
                .disabled(!viewModel.canSubmit)
                .padding(.top, Spacing.xs)
                .accessibilityIdentifier("logIn.submit")

                // Aux tailles d'accessibilité, le pied de page suit le formulaire au lieu de le couvrir.
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 0) { footer }
                        .frame(maxWidth: .infinity)
                        .padding(.top, Spacing.md)
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.xl)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) {
            // Masqué pendant la saisie : au-dessus du clavier, il couvrirait le bouton de connexion.
            if focusedField == nil && !dynamicTypeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.xxs) { footer }
                    VStack(spacing: 0) { footer }
                }
                .padding(.horizontal, Spacing.screenMargin)
            }
        }
        .background(.bgGrouped)
        .navigationBarTitleDisplayMode(.inline)
        .onSubmit {
            if focusedField == .email {
                focusedField = .password
            } else {
                focusedField = nil
                Task { await viewModel.submit() }
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        Text("Pas encore de compte ?")
            .font(AppFont.subheadline)
            .foregroundStyle(.textSecondary)
        Button("Créer un compte", action: onCreateAccount)
            .buttonStyle(.textAction)
            .accessibilityIdentifier("logIn.createAccount")
    }
}

#if DEBUG
#Preview("Log in, light") {
    NavigationStack {
        LogInView(
            viewModel: LogInViewModel(
                authRepository: FakeAuthRepository(),
                session: AppEnvironment.preview().session
            ),
            onCreateAccount: {}
        )
    }
}

#Preview("Log in, session expired, dark") {
    NavigationStack {
        LogInView(
            viewModel: LogInViewModel(
                authRepository: FakeAuthRepository(),
                session: AppEnvironment.preview().session,
                notice: .sessionExpired
            ),
            onCreateAccount: {}
        )
    }
    .preferredColorScheme(.dark)
}
#endif
