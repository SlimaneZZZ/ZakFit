import SwiftUI

enum AuthRoute: Hashable {
    case signUp
    case logIn(prefilledEmail: String?, notice: SessionNotice?)
}

// Parcours sans session : accueil, inscription, connexion. Après un 401, un 403 ou une
// déconnexion, il s'ouvre directement sur la connexion ; le retour mène à l'accueil.
struct AuthFlowView: View {
    let environment: AppEnvironment
    @State private var path: [AuthRoute]

    init(environment: AppEnvironment, entry: AuthEntry) {
        self.environment = environment
        switch entry {
        case .welcome:
            self.path = []
        case .logIn(let notice):
            self.path = [.logIn(prefilledEmail: nil, notice: notice)]
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            WelcomeView(
                onCreateAccount: { path.append(.signUp) },
                onLogIn: { path.append(.logIn(prefilledEmail: nil, notice: nil)) }
            )
            .navigationDestination(for: AuthRoute.self) { route in
                destination(for: route)
            }
        }
    }

    @ViewBuilder
    private func destination(for route: AuthRoute) -> some View {
        switch route {
        case .signUp:
            SignUpView(viewModel: SignUpViewModel(authRepository: environment.authRepository)) { email in
                // 201 sans jeton (US01) : on passe à la connexion, email prérempli.
                path = [.logIn(prefilledEmail: email, notice: nil)]
            }
        case .logIn(let email, let notice):
            LogInView(
                viewModel: LogInViewModel(
                    authRepository: environment.authRepository,
                    session: environment.session,
                    prefilledEmail: email,
                    notice: notice
                ),
                onCreateAccount: { path.append(.signUp) }
            )
        }
    }
}

#if DEBUG
#Preview("From welcome") {
    AuthFlowView(environment: .preview(), entry: .welcome)
}

#Preview("Session expired") {
    AuthFlowView(environment: .preview(), entry: .logIn(notice: .sessionExpired))
}
#endif
