import SwiftUI

enum AppTab: Hashable {
    case today
    case meals
    case activities
    case goals
    case history
}

// Arrivée : la barre à 5 onglets en verre de Figma (6:115). L'onglet Repas est branché, les autres sont provisoires.
struct MainTabView: View {
    let environment: AppEnvironment
    @State private var selection: AppTab = .today
    // Créé une fois par session ouverte : la journée affichée reste la même en changeant d'onglet.
    @State private var mealsViewModel: MealsViewModel
    // Comme les repas : les filtres de l'onglet Activités restent en changeant d'onglet.
    @State private var activitiesViewModel: ActivitiesViewModel
    // Lot Profil : l'onglet Objectifs garde son contenu en changeant d'onglet.
    @State private var goalsViewModel: GoalsViewModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(environment: AppEnvironment) {
        self.environment = environment
        self.mealsViewModel = MealsViewModel(
            dayRepository: environment.dayRepository,
            mealRepository: environment.mealRepository,
            foodRepository: environment.foodRepository,
            favoriteRepository: environment.favoriteMealRepository,
            clock: environment.clock,
            session: environment.session
        )
        self.activitiesViewModel = ActivitiesViewModel(
            repository: environment.activityRepository,
            healthService: environment.healthService,
            clock: environment.clock,
            session: environment.session
        )
        self.goalsViewModel = GoalsViewModel(environment: environment)
    }

    private var session: SessionStore { environment.session }

    var body: some View {
        TabView(selection: $selection) {
            Tab("Aujourd'hui", systemImage: "house", value: AppTab.today) {
                PlaceholderTabView(title: "Aujourd'hui", systemImage: "house")
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            .accessibilityIdentifier("tab.today")
            Tab("Repas", systemImage: "fork.knife", value: AppTab.meals) {
                MealsView(viewModel: mealsViewModel)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            .accessibilityIdentifier("tab.meals")
            Tab("Activités", systemImage: "dumbbell", value: AppTab.activities) {
                ActivitiesView(viewModel: activitiesViewModel)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            .accessibilityIdentifier("tab.activities")
            Tab("Objectifs", systemImage: "target", value: AppTab.goals) {
                GoalsView(viewModel: goalsViewModel)
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            .accessibilityIdentifier("tab.goals")
            Tab("Historique", systemImage: "chart.bar", value: AppTab.history) {
                PlaceholderTabView(title: "Historique", systemImage: "chart.bar")
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            .accessibilityIdentifier("tab.history")
        }
        // Sur iPad, la barre du haut (largeur régulière) cache Historique derrière un chevron :
        // en largeur compacte, la barre du bas montre les 5 onglets, comme sur iPhone (6:115).
        // Chaque écran garde la vraie largeur.
        .environment(\.horizontalSizeClass, .compact)
        // Import Santé à l'ouverture de la session : seulement avec le consentement actif et l'autorisation déjà demandée.
        .task { await environment.healthImport.importAutomatically(session: session) }
        // Fuseau de l'iPhone envoyé s'il diffère du profil (décision Q6).
        .task { await TimeZoneSync.run(environment: environment) }
    }
}

private struct PlaceholderTabView: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(title, systemImage: systemImage)
            } description: {
                Text("Cet écran arrive bientôt.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.bgGrouped)
            .navigationTitle(title)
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
