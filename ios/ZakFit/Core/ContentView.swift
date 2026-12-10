import SwiftUI

enum AppTab: Hashable {
    case today
    case meals
    case activities
    case goals
    case history
}

// La barre à 5 onglets en verre de Figma (6:115), pour une session ouverte ou pour la visite sans compte.
// Lit les Services dans l'environnement et les donne à MainTabs, qui crée les ViewModels des onglets.
struct ContentView: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(HealthImportStore.self) private var healthImportStore
    @Environment(\.mealService) private var mealService
    @Environment(\.foodService) private var foodService
    @Environment(\.favoriteMealService) private var favoriteMealService
    @Environment(\.activityService) private var activityService
    @Environment(\.activityGoalService) private var activityGoalService
    @Environment(\.calorieGoalService) private var calorieGoalService
    @Environment(\.healthProfileService) private var healthProfileService
    @Environment(\.weighInService) private var weighInService
    @Environment(\.reminderSettingsService) private var reminderSettingsService
    @Environment(\.healthConsentService) private var healthConsentService
    @Environment(\.profileService) private var profileService
    @Environment(\.dashboardService) private var dashboardService
    @Environment(\.historyService) private var historyService
    @Environment(\.healthKit) private var healthKit
    @Environment(\.notifications) private var notifications

    var body: some View {
        MainTabs(
            dashboardViewModel: DashboardViewModel(
                service: dashboardService,
                activityService: activityService,
                mealService: mealService,
                foodService: foodService,
                session: sessionStore
            ),
            mealsViewModel: MealsViewModel(
                mealService: mealService,
                foodService: foodService,
                favoriteService: favoriteMealService,
                session: sessionStore
            ),
            activitiesViewModel: ActivitiesViewModel(
                service: activityService,
                healthService: healthKit,
                session: sessionStore
            ),
            goalsViewModel: GoalsViewModel(
                session: sessionStore,
                calorieGoalService: calorieGoalService,
                activityGoalService: activityGoalService,
                weighInService: weighInService,
                reminderSettingsService: reminderSettingsService,
                healthProfileService: healthProfileService,
                healthConsentService: healthConsentService,
                profileService: profileService,
                foodService: foodService,
                healthKit: healthKit,
                notifications: notifications
            ),
            historyViewModel: HistoryViewModel(service: historyService, session: sessionStore)
        )
        // En visite, une écriture ouvre l'alerte « Créer un compte ».
        .guestSignUpAlert()
        // À l'ouverture des onglets, sauf pendant la visite : import Santé (consentement actif et autorisation
        // déjà demandée), fuseau de l'iPhone envoyé s'il diffère du profil (Q6), rappels reprogrammés (R3).
        .task {
            await healthImportStore.importAutomatically(session: sessionStore)
            await TimeZoneSync.run(session: sessionStore, service: profileService)
            await RemindersScheduling.rescheduleAtSessionStart(
                session: sessionStore,
                service: reminderSettingsService,
                notifications: notifications
            )
        }
    }
}

private struct MainTabs: View {
    @State private var selection: AppTab = .today
    // Créés une fois : chaque onglet garde son contenu (jour, filtres, période) en changeant d'onglet.
    @State private var dashboardViewModel: DashboardViewModel
    @State private var mealsViewModel: MealsViewModel
    @State private var activitiesViewModel: ActivitiesViewModel
    @State private var goalsViewModel: GoalsViewModel
    @State private var historyViewModel: HistoryViewModel
    @Environment(HealthImportStore.self) private var healthImportStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(
        dashboardViewModel: DashboardViewModel,
        mealsViewModel: MealsViewModel,
        activitiesViewModel: ActivitiesViewModel,
        goalsViewModel: GoalsViewModel,
        historyViewModel: HistoryViewModel
    ) {
        _dashboardViewModel = State(initialValue: dashboardViewModel)
        _mealsViewModel = State(initialValue: mealsViewModel)
        _activitiesViewModel = State(initialValue: activitiesViewModel)
        _goalsViewModel = State(initialValue: goalsViewModel)
        _historyViewModel = State(initialValue: historyViewModel)
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Aujourd'hui", systemImage: "house", value: AppTab.today) {
                DashboardView(viewModel: dashboardViewModel)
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
                HistoryView(viewModel: historyViewModel)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
                    .guestTourBanner()
            }
            .accessibilityIdentifier("tab.history")
        }
        // Sur iPad, la barre du haut (largeur régulière) cache Historique derrière un chevron :
        // en largeur compacte, la barre du bas montre les 5 onglets, comme sur iPhone (6:115).
        // Chaque écran garde la vraie largeur.
        .environment(\.horizontalSizeClass, .compact)
        // L'onglet affiché est relu au retour au premier plan (minuit passé, autre appareil)
        // et après un import Santé (séances et pesées importées).
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reloadSelectedTab() }
        }
        .onChange(of: healthImportStore.completedImports) {
            reloadSelectedTab()
        }
    }

    private func reloadSelectedTab() {
        Task {
            switch selection {
            case .today: await dashboardViewModel.load()
            case .meals: await mealsViewModel.load()
            case .activities: await activitiesViewModel.load()
            case .goals: await goalsViewModel.load()
            case .history: await historyViewModel.load()
            }
        }
    }
}

#if DEBUG
#Preview("Tabs, light") {
    ContentView()
        .environment(SessionStore.preview())
        .environment(HealthImportStore.preview)
}

#Preview("Tabs, dark") {
    ContentView()
        .environment(SessionStore.preview())
        .environment(HealthImportStore.preview)
        .preferredColorScheme(.dark)
}
#endif
