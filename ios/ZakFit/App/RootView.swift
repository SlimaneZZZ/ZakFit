import SwiftUI

// Choisit l'écran selon l'état de la session.
struct RootView: View {
    let environment: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase
    // Créé une fois à l'entrée dans le consentement, et non à chaque évaluation du corps.
    @State private var consentViewModel: ConsentViewModel?
    // Questionnaire qui suit le consentement accordé (lot Profil), créé une fois par passage.
    @State private var questionnaireViewModel: QuestionnaireViewModel?
    // Vrai entre le passage en arrière-plan et le retour : une alerte ou le Centre de contrôle (inactive → active)
    // ne relance ni la relecture du profil ni l'import Santé.
    @State private var cameFromBackground = false
    // Visite sans compte : créée à l'entrée dans `.guestTour`, jetée à la sortie avec ses données d'exemple.
    @State private var guestTour: GuestTour?

    private var session: SessionStore { environment.session }

    var body: some View {
        content
            .tint(.accentColor)
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background:
                    cameFromBackground = true
                case .active where cameFromBackground:
                    cameFromBackground = false
                    Task {
                        await ForegroundRefresh.run(
                            session: session,
                            healthImport: environment.healthImport,
                            dataRefresh: environment.dataRefresh
                        )
                    }
                default:
                    break
                }
            }
            .onChange(of: session.state, initial: true) { _, state in
                updateConsentViewModel(for: state)
                updateGuestTour(for: state)
                // Hors session : plus aucun rappel programmé (déconnexion, compte supprimé, session expirée).
                if case .signedOut = state {
                    Task { await environment.notificationScheduler.cancelAll() }
                }
            }
            .onChange(of: session.isQuestionnairePending, initial: true) { _, pending in
                updateQuestionnaireViewModel(pending: pending)
            }
    }

    // Un nouveau ViewModel par passage dans le consentement : rien ne reste d'une session à l'autre.
    private func updateConsentViewModel(for state: SessionState) {
        guard case .needsConsent = state else {
            consentViewModel = nil
            return
        }
        if consentViewModel == nil {
            consentViewModel = ConsentViewModel(
                repository: environment.healthConsentRepository,
                session: session
            )
        }
    }

    // Un environnement d'exemple neuf par visite, sur l'horloge de l'app ; rien ne reste après la sortie.
    private func updateGuestTour(for state: SessionState) {
        guard case .guestTour = state else {
            guestTour = nil
            return
        }
        if guestTour == nil {
            guestTour = GuestTour(session: session, environment: .guestTour(clock: environment.clock))
        }
    }

    private func updateQuestionnaireViewModel(pending: Bool) {
        guard pending, case .signedIn(let profile) = session.state else {
            questionnaireViewModel = nil
            return
        }
        if questionnaireViewModel == nil {
            let generation = session.generation
            questionnaireViewModel = QuestionnaireViewModel(
                mode: .onboarding,
                environment: environment,
                consentActive: profile.healthConsentActive
            ) { [session] goal in
                if goal != nil, case .signedIn(let current) = session.state {
                    session.updateProfile(current.replacing(calorieGoalDefined: true), from: generation)
                }
                session.finishQuestionnaire(from: generation)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.state {
        case .launching:
            LaunchView()
        case .launchFailed(let error):
            LaunchFailedView(error: error) {
                Task { await session.retryRestore() }
            }
        case .signedOut(let entry):
            AuthFlowView(environment: environment, entry: entry)
                .id(entry)
        case .needsConsent:
            if let consentViewModel {
                ConsentView(viewModel: consentViewModel)
            } else {
                // Le temps d'une image, avant que onChange crée le ViewModel.
                Color.bgGrouped.ignoresSafeArea()
            }
        case .signedIn:
            if session.isQuestionnairePending, let questionnaireViewModel {
                QuestionnaireView(viewModel: questionnaireViewModel)
            } else {
                MainTabView(environment: environment)
            }
        case .guestTour:
            if let guestTour {
                GuestTourView(tour: guestTour)
            } else {
                // Le temps d'une image, avant que onChange crée la visite.
                Color.bgGrouped.ignoresSafeArea()
            }
        }
    }
}

// Retour depuis l'arrière-plan : le profil est relu, puis Santé est importé (accord santé actif dans le profil
// relu, autorisation déjà demandée, un seul import à la fois). Comme à l'ouverture des onglets, rien n'est
// importé pendant le questionnaire : les onglets ne sont pas encore affichés.
// Sans cet import, l'énergie active, les séances et les pesées de Santé restaient figées tant que l'app vivait.
// Ensuite, les onglets relisent l'API : le jour a pu changer pendant l'absence (relecture logique, I2 et I3).
@MainActor
enum ForegroundRefresh {
    static func run(session: SessionStore, healthImport: HealthImportStore, dataRefresh: DataRefreshSignal) async {
        await session.refresh()
        guard !session.isQuestionnairePending else { return }
        await healthImport.importAutomatically(session: session)
        dataRefresh.dataChanged()
    }
}

// Pendant la vérification du jeton au lancement.
private struct LaunchView: View {
    var body: some View {
        VStack(spacing: Spacing.xl) {
            LogoView(height: 96)
            ProgressView()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bgSurface)
    }
}

// Le profil n'a pas pu être vérifié : API arrêtée ou réseau coupé.
private struct LaunchFailedView: View {
    let error: AppError
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Impossible d'ouvrir ta session", systemImage: "wifi.exclamationmark")
        } description: {
            Text(error.message)
        } actions: {
            Button("Réessayer", action: retry)
                .buttonStyle(.primaryAction)
                .frame(maxWidth: 320)
                .accessibilityIdentifier("launchFailed.retry")
        }
        .background(.bgGrouped)
    }
}

#if DEBUG
#Preview("Welcome") {
    RootView(environment: .preview(sessionState: .signedOut(.welcome)))
}

#Preview("Signed in, dark") {
    RootView(environment: .preview(signedIn: true, sessionState: .signedIn(.sample)))
        .preferredColorScheme(.dark)
}

#Preview("Guest tour") {
    RootView(environment: .preview(sessionState: .guestTour))
}

#Preview("Launch failed") {
    RootView(environment: .preview(sessionState: .launchFailed(.network)))
}
#endif
