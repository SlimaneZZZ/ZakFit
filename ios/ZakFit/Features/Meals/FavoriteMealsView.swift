import SwiftUI

// « Partir d'un favori » (Figma Favorite meals 40:1213), en feuille depuis le menu du « + » de l'écran Repas
// (décision Q4) : favoris triés par nom avec leurs totaux, texte de Figma en pied. Choisir un favori ferme la feuille
// et ouvre l'éditeur prérempli. Renommer et supprimer (non maquettés) passent par le menu « … » de chaque favori.
struct FavoriteMealsView: View {
    @State private var viewModel: FavoriteMealsViewModel
    @State private var nameEditor: FavoriteNameEditor?
    @State private var showsNameAlert = false
    @State private var pendingDeletion: FavoriteMeal?
    // Lecture du favori choisi : annulée si la feuille se ferme avant la réponse, pour qu'aucun éditeur ne s'ouvre plus tard.
    @State private var choosing: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    // Éditeur prérempli, ouvert par l'écran Repas une fois cette feuille fermée.
    private let onChoose: (MealEditorViewModel) -> Void

    init(viewModel: FavoriteMealsViewModel, onChoose: @escaping (MealEditorViewModel) -> Void) {
        self.viewModel = viewModel
        self.onChoose = onChoose
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    content
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.md)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(.bgGrouped)
            .navigationTitle("Partir d'un favori")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("favorites.close")
                }
            }
            .task { await viewModel.load() }
            .refreshable { await viewModel.load() }
            .onDisappear {
                choosing?.cancel()
                choosing = nil
            }
            .favoriteNameAlert(
                title: Text("Renommer le favori"),
                editor: $nameEditor,
                isPresented: $showsNameAlert
            ) { _ in
                Task { await viewModel.load() }
            }
            // Comme la suppression d'un repas (décision D2) : alerte centrée, « Annuler » visible.
            .alert(
                Text("Supprimer ce favori ?"),
                isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
                presenting: pendingDeletion
            ) { favorite in
                Button("Annuler", role: .cancel) {}
                    .accessibilityIdentifier("favorites.cancelDelete")
                Button("Supprimer", role: .destructive) {
                    Task { await viewModel.delete(favorite) }
                }
                .accessibilityIdentifier("favorites.confirmDelete")
            } message: { favorite in
                Text("« \(favorite.name) » sera supprimé. Les repas déjà enregistrés ne changent pas.", comment: "Confirmation de suppression d'un favori : son nom.")
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
        case .failed(let error):
            ErrorBanner(error: error)
            Button("Réessayer") {
                Task { await viewModel.load() }
            }
            .buttonStyle(.secondaryAction)
        case .loaded(let favorites) where favorites.isEmpty:
            ContentUnavailableView {
                Label { Text("Aucun favori pour l'instant") } icon: { ScaledPictogramView(.favorite, size: PictogramSize.emptyState, relativeTo: .largeTitle) }
            } description: {
                Text("Enregistre un repas comme favori depuis son menu « … » sur l'écran Repas.")
            }
            .accessibilityIdentifier("favorites.empty")
        case .loaded(let favorites):
            if let error = viewModel.actionError {
                ErrorBanner(error: error)
            }
            VStack(spacing: 0) {
                ForEach(Array(favorites.enumerated()), id: \.element.id) { index, favorite in
                    if index > 0 {
                        Divider()
                            .overlay(Color.borderSeparator)
                            .padding(.leading, Spacing.md)
                    }
                    FavoriteRow(
                        favorite: favorite,
                        isBusy: viewModel.busyFavoriteID == favorite.id,
                        onChoose: { choose(favorite) },
                        onRename: {
                            nameEditor = viewModel.makeRenameEditor(for: favorite)
                            showsNameAlert = true
                        },
                        onDelete: {
                            viewModel.clearActionError()
                            pendingDeletion = favorite
                        }
                    )
                    .accessibilityIdentifier("favorites.row.\(index)")
                }
            }
            .card(padding: 0)
            Text("Le repas créé reprend les aliments et les quantités du favori, avec les valeurs actuelles de la base. Tu peux le modifier avant de l'enregistrer.")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Spacing.xxs)
        }
    }

    private func choose(_ favorite: FavoriteMeal) {
        choosing?.cancel()
        choosing = Task {
            // openEditor rend nil si la tâche est annulée (feuille fermée pendant la lecture).
            guard let editor = await viewModel.openEditor(for: favorite), !Task.isCancelled else { return }
            onChoose(editor)
            dismiss()
        }
    }
}

// Ligne d'un favori (Food Row) : nom, « 3 aliments · flocons, lait, banane », total en kcal, et son menu « … ».
private struct FavoriteRow: View {
    let favorite: FavoriteMeal
    let isBusy: Bool
    let onChoose: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onChoose) {
                FoodRow(
                    name: favorite.name,
                    detail: detail,
                    // Sans les lignes archivées : le total du repas qui sera créé (elles sont retirées à l'ouverture).
                    energy: Text("\(NutritionFormat.kcal(favorite.usableTotals.kcal)) kcal", comment: "Énergie, en kilocalories."),
                    ciqualCode: favorite.usableLines.first { $0.ciqualCode != nil }?.ciqualCode
                )
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .accessibilityHint(Text("Crée un repas à partir de ce favori."))

            if isBusy {
                ProgressView()
                    .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                    .padding(.trailing, Spacing.xs)
            } else {
                Menu {
                    Button("Renommer", systemImage: "pencil", action: onRename)
                        .accessibilityIdentifier("favorites.action.rename")
                    Button("Supprimer le favori", systemImage: "trash", role: .destructive, action: onDelete)
                        .accessibilityIdentifier("favorites.action.delete")
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(.fillSecondary, in: .circle)
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .accessibilityLabel(Text("Actions du favori"))
                .accessibilityHint(Text(verbatim: favorite.name))
                .padding(.trailing, Spacing.xs)
            }
        }
    }

    // Nombre d'aliments, puis leurs noms (Figma : « 4 aliments · flocons, lait, banane, miel »). Les aliments archivés
    // ne sont ni comptés ni nommés, seulement signalés (« · 1 archivé ») : ils ne passeront pas dans le repas.
    private var detail: Text {
        let usable = favorite.usableLines
        let names = usable.map(\.foodName.localized).joined(separator: ", ")
        let count = usable.count
        let archived = favorite.archivedLineCount
        if count == 0 {
            return Text("Tous ses aliments sont archivés.", comment: "Favori dont chaque aliment est archivé (RG22) : il ne peut plus servir.")
        }
        guard archived > 0 else {
            return count == 1
                ? Text("1 aliment · \(names)", comment: "Favori : un aliment, puis son nom.")
                : Text("\(count) aliments · \(names)", comment: "Favori : nombre d'aliments, puis leurs noms.")
        }
        let archivedText = archived == 1
            ? String(localized: "1 archivé", comment: "Favori : une ligne porte un aliment archivé (RG22).")
            : String(localized: "\(archived) archivés", comment: "Favori : nombre de lignes dont l'aliment est archivé (RG22).")
        return count == 1
            ? Text("1 aliment · \(names) · \(archivedText)", comment: "Favori : un aliment, son nom, puis le nombre d'aliments archivés.")
            : Text("\(count) aliments · \(names) · \(archivedText)", comment: "Favori : nombre d'aliments, leurs noms, puis le nombre d'aliments archivés.")
    }
}

extension View {
    // Alerte du nom d'un favori (création ou renommage), avec un champ. Un refus (409, nom vide) rouvre l'alerte
    // avec la saisie gardée et le message sous le titre.
    func favoriteNameAlert(
        title: Text,
        editor: Binding<FavoriteNameEditor?>,
        isPresented: Binding<Bool>,
        onSaved: @escaping (FavoriteMeal) -> Void
    ) -> some View {
        modifier(FavoriteNameAlert(title: title, editor: editor, isPresented: isPresented, onSaved: onSaved))
    }
}

private struct FavoriteNameAlert: ViewModifier {
    let title: Text
    @Binding var editor: FavoriteNameEditor?
    @Binding var isPresented: Bool
    let onSaved: (FavoriteMeal) -> Void

    func body(content: Content) -> some View {
        content.alert(title, isPresented: $isPresented, presenting: editor) { editor in
            @Bindable var editor = editor
            if editor.hasLines {
                TextField("Nom du favori", text: $editor.name)
                    .accessibilityIdentifier("favoriteName.field")
                Button("Annuler", role: .cancel) { self.editor = nil }
                    .accessibilityIdentifier("favoriteName.cancel")
                Button("Enregistrer") {
                    Task {
                        if let favorite = await editor.save() {
                            self.editor = nil
                            onSaved(favorite)
                        } else {
                            // Refus : l'alerte revient avec la saisie et le message.
                            isPresented = true
                        }
                    }
                }
                .accessibilityIdentifier("favoriteName.save")
            } else {
                Button("OK", role: .cancel) { self.editor = nil }
            }
        } message: { editor in
            if let message = editor.errorMessage {
                Text(message)
            } else {
                Text("De 1 à 80 caractères.", comment: "Aide du nom d'un favori.")
            }
        }
    }
}
