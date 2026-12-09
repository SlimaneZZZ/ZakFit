import Observation
import SwiftUI

// Les données de l'API ont pu changer hors de l'écran affiché : retour au premier plan (jour changé, autre appareil)
// ou import Santé réussi. Les onglets relancent leur chargement à chaque signal (relecture logique, I3).
@MainActor
@Observable
final class DataRefreshSignal {
    private(set) var version = 0

    func dataChanged() {
        version += 1
    }
}

extension HealthImportStore {
    // Import automatique, puis signal aux onglets s'il a réussi : leurs chiffres viennent de l'API.
    func importAutomatically(session: SessionStore, signal: DataRefreshSignal) async {
        let previousImports = completedImports
        await importAutomatically(session: session)
        if completedImports != previousImports { signal.dataChanged() }
    }
}

extension View {
    // Comme .task(id:), relancé aussi à chaque signal de DataRefreshSignal (posé dans l'environnement par MainTabView).
    func refreshingTask<ID: Equatable>(id: ID, _ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        modifier(RefreshingTask(id: id, action: action))
    }

    // Comme .task : à chaque apparition, et à chaque signal.
    func refreshingTask(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        refreshingTask(id: 0, action)
    }
}

private struct RefreshingTask<ID: Equatable>: ViewModifier {
    let id: ID
    let action: @MainActor @Sendable () async -> Void
    // Absent (aperçus, écrans hors onglets) : un simple .task(id:).
    @Environment(DataRefreshSignal.self) private var signal: DataRefreshSignal?

    func body(content: Content) -> some View {
        content.task(id: Key(id: id, version: signal?.version ?? 0)) { await action() }
    }

    private struct Key: Equatable {
        let id: ID
        let version: Int
    }
}
