import SwiftUI

// Écran « App Santé » des réglages. Provisoire : le lot HealthKit du jalon 3 le remplace.
struct HealthSettingsView: View {
    let environment: AppEnvironment

    var body: some View {
        ContentUnavailableView {
            Label("App Santé", systemImage: "heart")
        } description: {
            Text("Cet écran arrive bientôt.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bgGrouped)
        .navigationTitle("App Santé")
    }
}
