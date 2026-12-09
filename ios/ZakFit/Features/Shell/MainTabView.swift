import SwiftUI

enum AppTab: Hashable {
    case today
    case meals
    case activities
    case goals
    case history
}

// Arrivée : la barre à 5 onglets en verre de Figma (6:115). Les 5 onglets sont branchés depuis le 09/12.
struct MainTabView: View {
    let environment: AppEnvironment
    @State private var selection: AppTab = .today
    // Créé une fois par session ouverte : la journée affichée reste la même en changeant d'onglet.
    @State private var mealsViewModel: MealsViewModel
    // Comme les repas : les filtres de l'onglet Activités restent en changeant d'onglet.
    @State private var activitiesViewModel: ActivitiesViewModel
    // Lot Profil : l'onglet Objectifs garde son contenu en changeant d'onglet.
    @State private var goalsViewModel: GoalsViewModel
    // Lot D : le tableau de bord garde son dernier contenu en changeant d'onglet (rechargé au retour).
    @State private var dashboardViewModel: DashboardViewModel
    // Lot H : l'onglet Historique garde sa période en changeant d'onglet.
    @State private var historyViewModel: HistoryViewModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(environment: AppEnvironment) {
        self.environment = environment
        self.mealsViewModel = MealsViewModel(
            dayRepository: environment.dayRepository,
            mealRepository: environment.mealRepository,
            foodRepository: environment.foodRepository,
            favoriteRepository: environment.favoriteMealRepository,
            clock: environment.clock,
            session: environment.session,
            photoAnalyzer: environment.mealPhotoAnalyzer
        )
        self.activitiesViewModel = ActivitiesViewModel(
            repository: environment.activityRepository,
            healthService: environment.healthService,
            clock: environment.clock,
            session: environment.session
        )
        self.goalsViewModel = GoalsViewModel(environment: environment)
        self.dashboardViewModel = DashboardViewModel(environment: environment)
        self.historyViewModel = HistoryViewModel(
            repository: environment.historyRepository,
            clock: environment.clock,
            session: environment.session
        )
    }

    private var session: SessionStore { environment.session }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Aujourd'hui", systemImage: "house", value: AppTab.today) {
                DashboardView(environment: environment, viewModel: dashboardViewModel)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
                    .guestTourBanner()
            }
            .accessibilityIdentifier("tab.today")
            Tab("Repas", systemImage: "fork.knife", value: AppTab.meals) {
                MealsView(viewModel: mealsViewModel)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
                    .guestTourBanner()
            }
            .accessibilityIdentifier("tab.meals")
            Tab("Activités", systemImage: "dumbbell", value: AppTab.activities) {
                ActivitiesView(viewModel: activitiesViewModel)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
                    .guestTourBanner()
            }
            .accessibilityIdentifier("tab.activities")
            Tab("Objectifs", systemImage: "target", value: AppTab.goals) {
                GoalsView(viewModel: goalsViewModel)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
                    .guestTourBanner()
            }
            .accessibilityIdentifier("tab.goals")
            Tab("Historique", systemImage: "chart.bar", value: AppTab.history) {
                HistoryView(viewModel: historyViewModel, environment: environment)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
                    .guestTourBanner()
            }
            .accessibilityIdentifier("tab.history")
        }
        // Sur iPad, la barre du haut (largeur régulière) cache Historique derrière un chevron :
        // en largeur compacte, la barre du bas montre les 5 onglets, comme sur iPhone (6:115).
        // Chaque écran garde la vraie largeur.
        .environment(\.horizontalSizeClass, .compact)
        // Signal de rechargement des onglets (retour au premier plan, import Santé réussi).
        .environment(environment.dataRefresh)
        // Les trois tâches d'ouverture de session sont sautées pendant la visite sans compte (environment.isGuestTour) :
        // rien n'est importé de Santé, aucun fuseau n'est envoyé, aucun rappel n'est programmé.
        // Import Santé à l'ouverture de la session : seulement avec le consentement actif et l'autorisation déjà demandée.
        // S'il réussit, l'onglet affiché relit l'API : son premier chargement est parti avant l'import (I3).
        .task {
            guard !environment.isGuestTour else { return }
            await environment.healthImport.importAutomatically(session: session, signal: environment.dataRefresh)
        }
        // Fuseau de l'iPhone envoyé s'il diffère du profil (décision Q6).
        .task {
            guard !environment.isGuestTour else { return }
            await TimeZoneSync.run(environment: environment)
        }
        // Rappels reprogrammés à l'ouverture de la session, sans demander l'autorisation (réserve R3 du lot Profil).
        .task {
            guard !environment.isGuestTour else { return }
            await RemindersScheduling.rescheduleAtSessionStart(environment: environment)
        }
    }
}

#if DEBUG
#Preview("Tabs, light") {
    MainTabView(environment: AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample)))
}

#Preview("Tabs, dark") {
    MainTabView(environment: AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample)))
        .preferredColorScheme(.dark)
}
#endif
