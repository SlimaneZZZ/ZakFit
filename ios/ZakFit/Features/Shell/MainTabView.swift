import SwiftUI

enum AppTab: Hashable {
    case today
    case meals
    case activities
    case goals
    case history
}

// Arrivée : la barre à 5 onglets en verre de Figma (6:115), écrans provisoires.
struct MainTabView: View {
    let session: SessionStore
    @State private var selection: AppTab = .today
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        TabView(selection: $selection) {
            Tab("Aujourd'hui", systemImage: "house", value: AppTab.today) {
                PlaceholderTabView(title: "Aujourd'hui", systemImage: "house")
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            .accessibilityIdentifier("tab.today")
            Tab("Repas", systemImage: "fork.knife", value: AppTab.meals) {
                PlaceholderTabView(title: "Repas", systemImage: "fork.knife")
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            .accessibilityIdentifier("tab.meals")
            Tab("Activités", systemImage: "dumbbell", value: AppTab.activities) {
                PlaceholderTabView(title: "Activités", systemImage: "dumbbell")
                    .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            .accessibilityIdentifier("tab.activities")
            Tab("Objectifs", systemImage: "target", value: AppTab.goals) {
                GoalsPlaceholderView(session: session)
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

// Onglet Objectifs provisoire : la déconnexion (32:595) et la mention médicale (RG50).
private struct GoalsPlaceholderView: View {
    let session: SessionStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    Text("Tes objectifs arrivent bientôt.")
                        .font(AppFont.body)
                        .foregroundStyle(.textSecondary)

                    Button("Se déconnecter") { session.logOut() }
                        .buttonStyle(.textAction)
                        .frame(maxWidth: .infinity)
                        .card(padding: Spacing.xxs)
                        .accessibilityIdentifier("goals.logOut")

                    if let error = session.logOutError {
                        ErrorBanner(error: error)
                    }

                    MedicalNotice()
                }
                .padding(Spacing.screenMargin)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(.bgGrouped)
            .navigationTitle("Objectifs")
        }
    }
}

#if DEBUG
#Preview("Tabs, light") {
    MainTabView(session: AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample)).session)
}

#Preview("Tabs, dark") {
    MainTabView(session: AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample)).session)
        .preferredColorScheme(.dark)
}
#endif
