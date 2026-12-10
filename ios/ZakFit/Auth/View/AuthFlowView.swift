import SwiftUI

enum AuthRoute: Hashable {
    case signUp
    case logIn(prefilledEmail: String?, notice: AppError?)
}

// Parcours sans session : accueil, inscription, connexion. Après un 401, un 403 ou une
// déconnexion, il s'ouvre directement sur la connexion ; le retour mène à l'accueil.
// Depuis l'alerte de la visite sans compte, il s'ouvre sur l'inscription.
struct AuthFlowView: View {
    @Environment(SessionStore.self) private var sessionStore
    @State private var path: [AuthRoute]

    init(entry: AuthEntry) {
        switch entry {
        case .welcome:
            self.path = []
        case .logIn(let notice):
            self.path = [.logIn(prefilledEmail: nil, notice: notice)]
        case .signUp:
            self.path = [.signUp]
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            WelcomeView(
                onCreateAccount: { path.append(.signUp) },
                onLogIn: { path.append(.logIn(prefilledEmail: nil, notice: nil)) },
                onDiscover: { sessionStore.startGuestTour() }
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
            SignUpView(viewModel: SignUpViewModel(session: sessionStore)) { email in
                // 201 sans jeton (US01) : on passe à la connexion, email prérempli.
                path = [.logIn(prefilledEmail: email, notice: nil)]
            }
        case .logIn(let email, let notice):
            LogInView(
                viewModel: LogInViewModel(
                    session: sessionStore,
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
    AuthFlowView(entry: .welcome)
        .environment(SessionStore.preview())
}

#Preview("Session expired") {
    AuthFlowView(entry: .logIn(notice: .unauthorized))
        .environment(SessionStore.preview())
}
#endif
