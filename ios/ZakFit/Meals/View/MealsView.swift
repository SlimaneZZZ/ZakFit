import SwiftUI

// Écran Repas (Figma Meals 23:123, sombre 32:123) : barre du jour, une carte par repas, dans l'ordre de la journée.
// Pas d'heure de repas (décision Q1) : l'API ne garde que le jour. Menu d'un repas (Meal actions 40:1373) :
// « Modifier », « Enregistrer comme favori » (nom prérempli, décision Q10) et « Supprimer le repas ».
// Le « + » ouvre le choix : « Nouveau repas » ou « Partir d'un favori » (décision Q4).
struct MealsView: View {
    @State private var viewModel: MealsViewModel
    @State private var editor: MealEditorViewModel?
    // Repas dont la suppression attend la confirmation (US16).
    @State private var pendingDeletion: Meal?
    // Le « + » : choix entre un nouveau repas et un favori.
    @State private var showsAddChoices = false
    // « Partir d'un favori » : la feuille des favoris, puis l'éditeur choisi, ouvert une fois la feuille fermée.
    @State private var favorites: FavoriteMealsViewModel?
    @State private var chosenFavoriteEditor: MealEditorViewModel?
    // « Enregistrer comme favori » : alerte du nom, puis confirmation discrète.
    @State private var favoriteNameEditor: FavoriteNameEditor?
    @State private var showsFavoriteNameAlert = false
    @State private var savedFavoriteName: String?
    // Visite sans compte : chaque écriture ouvre l'alerte « Créer un compte ».
    @Environment(SessionStore.self) private var sessionStore

    init(viewModel: MealsViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    WideScreenTitle("Repas")
                    DaySwitcher(viewModel: viewModel)
                    content
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.bottom, Spacing.lg)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(.bgGrouped)
            .navigationTitle("Repas")
            .wideScreenTitleBar()
            .toolbar {
                // Un simple bouton, comme le « + » des Activités : un menu dans la barre était dessiné aplati.
                // Le choix entre les deux façons d'ajouter s'ouvre ensuite.
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsAddChoices = true
                    } label: {
                        Label("Ajouter un repas", systemImage: "plus")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.accentDefault)
                    .accessibilityIdentifier("meals.add")
                    // Posé sur le bouton : la bulle du choix part du « + ».
                    .confirmationDialog(Text("Ajouter un repas"), isPresented: $showsAddChoices) {
                        Button("Nouveau repas") {
                            if sessionStore.canWrite() {
                                savedFavoriteName = nil
                                editor = viewModel.makeEditor()
                            }
                        }
                        .accessibilityIdentifier("meals.add.new")
                        Button("Partir d'un favori") {
                            if sessionStore.canWrite() {
                                savedFavoriteName = nil
                                // Un éditeur resté d'une feuille précédente ne doit pas s'ouvrir à la fermeture de celle-ci.
                                chosenFavoriteEditor = nil
                                favorites = viewModel.makeFavorites()
                            }
                        }
                        .accessibilityIdentifier("meals.add.favorite")
                    }
                }
            }
            .task(id: viewModel.day) {
                await viewModel.load()
            }
            .refreshable {
                await viewModel.load()
            }
            .sheet(item: $editor, onDismiss: { Task { await viewModel.editorClosed() } }) { editor in
                MealEditorView(viewModel: editor)
            }
            // L'éditeur choisi s'ouvre une fois la feuille des favoris fermée (deux feuilles ne se superposent pas).
            .sheet(item: $favorites, onDismiss: {
                if let chosen = chosenFavoriteEditor {
                    chosenFavoriteEditor = nil
                    editor = viewModel.open(chosen)
                }
            }) { favorites in
                FavoriteMealsView(viewModel: favorites) { chosen in
                    chosenFavoriteEditor = chosen
                }
            }
            .favoriteNameAlert(
                title: Text("Enregistrer comme favori"),
                editor: $favoriteNameEditor,
                isPresented: $showsFavoriteNameAlert
            ) { favorite in
                savedFavoriteName = favorite.name
            }
            // Alerte centrée (décision D2) : « Annuler » toujours visible, « Supprimer » en rouge.
            .alert(
                Text("Supprimer ce repas ?"),
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                presenting: pendingDeletion
            ) { meal in
                Button("Annuler", role: .cancel) {}
                    .accessibilityIdentifier("meals.cancelDelete")
                Button("Supprimer", role: .destructive) {
                    Task { await viewModel.delete(meal) }
                }
                .accessibilityIdentifier("meals.confirmDelete")
            } message: { meal in
                Text("\(String(localized: meal.mealType.title)) et ses aliments seront supprimés. Cette action est définitive.", comment: "Confirmation de suppression d'un repas : type du repas.")
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
                .accessibilityIdentifier("meals.loading")
        case .failed(let error):
            VStack(spacing: Spacing.md) {
                ErrorBanner(error: error)
                Button("Réessayer") {
                    Task { await viewModel.load() }
                }
                .buttonStyle(.secondaryAction)
                .accessibilityIdentifier("meals.retry")
            }
        case .loaded:
            if let error = viewModel.actionError {
                ErrorBanner(error: error)
            }
            if let name = savedFavoriteName {
                Label {
                    Text("« \(name) » est dans tes favoris.", comment: "Confirmation : le repas est enregistré comme favori.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "star.fill")
                }
                .font(AppFont.footnote)
                .foregroundStyle(.statusSuccessText)
                .padding(Spacing.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.statusSuccessSoft, in: .rect(cornerRadius: Radius.banner, style: .continuous))
                .accessibilityIdentifier("meals.favoriteSaved")
            }
            ForEach(viewModel.displayedSections) { section in
                if section.meals.isEmpty {
                    EmptyMealCard(mealType: section.mealType) {
                        if sessionStore.canWrite() { editor = viewModel.makeEditor(mealType: section.mealType) }
                    }
                } else {
                    ForEach(section.meals) { meal in
                        MealCard(
                            meal: meal,
                            isDeleting: viewModel.deletingMealID == meal.id,
                            onEdit: { if sessionStore.canWrite() { editor = viewModel.makeEditor(for: meal) } },
                            onSaveAsFavorite: {
                                if sessionStore.canWrite() {
                                    savedFavoriteName = nil
                                    favoriteNameEditor = viewModel.makeFavoriteNameEditor(for: meal)
                                    showsFavoriteNameAlert = true
                                }
                            },
                            onDelete: {
                                if sessionStore.canWrite() {
                                    viewModel.clearActionError()
                                    pendingDeletion = meal
                                }
                            }
                        )
                    }
                }
            }
        }
    }
}

// Barre du jour en verre : jour précédent, jour affiché et total face à la cible, jour suivant (jamais au-delà d'aujourd'hui).
private struct DaySwitcher: View {
    let viewModel: MealsViewModel

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Button {
                viewModel.showPreviousDay()
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Jour précédent"))
            .accessibilityIdentifier("meals.previousDay")

            VStack(spacing: 0) {
                DayLabel(day: viewModel.day, today: viewModel.today)
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    // En très grand texte, « Aujourd'hui » rétrécit au lieu de se couper en « Aujourd'-hui ».
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                DaySummaryText(summary: viewModel.summary)
                    .font(AppFont.caption)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
                    .accessibilityIdentifier("meals.summary")
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)

            Button {
                viewModel.showNextDay()
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                    .contentShape(.rect)
            }
            .disabled(!viewModel.canShowNextDay)
            .accessibilityLabel(Text("Jour suivant"))
            .accessibilityIdentifier("meals.nextDay")
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(.textPrimary)
        .buttonStyle(.plain)
        // Boutons de 44 pt et marge de 4 pt : la barre garde ses 52 pt de haut.
        .padding(Spacing.xxs)
        .frame(minHeight: 52)
        .glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous))
    }
}

// « Aujourd'hui », ou le jour en toutes lettres (« lundi 7 décembre »).
struct DayLabel: View {
    let day: LocalDate
    let today: LocalDate

    var body: some View {
        if day == today {
            Text("Aujourd'hui")
        } else {
            Text(day.noon(in: .current), format: .dateTime.weekday(.wide).day().month(.wide))
        }
    }
}

// « 1 240 / 2 440 kcal », ou « 1 240 kcal » sans objectif ; un tiret pendant le chargement.
private struct DaySummaryText: View {
    let summary: DaySummary?

    var body: some View {
        if let summary {
            let consumed = NutritionFormat.kcal(summary.consumedKcal)
            if let target = summary.targetKcal {
                Text("\(consumed) / \(NutritionFormat.kcal(Decimal(target))) kcal", comment: "Bandeau du jour : consommé / cible.")
            } else {
                Text("\(consumed) kcal", comment: "Énergie, en kilocalories.")
            }
        } else {
            Text(verbatim: "–")
                .accessibilityHidden(true)
        }
    }
}

// Carte d'un repas : type, total et menu (`ellipsis`), puis ses lignes (Food Row).
private struct MealCard: View {
    let meal: Meal
    let isDeleting: Bool
    let onEdit: () -> Void
    let onSaveAsFavorite: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Spacing.xs) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(meal.mealType.title)
                        .font(AppFont.headline)
                        .foregroundStyle(.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(NutritionFormat.kcal(meal.totals.kcal)) kcal", comment: "Énergie, en kilocalories.")
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                        .monospacedDigit()
                }
                .padding(.top, Spacing.xxs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)

                if isDeleting {
                    ProgressView()
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                } else {
                    Menu {
                        Button("Modifier", systemImage: "pencil", action: onEdit)
                            .accessibilityIdentifier("meals.action.edit")
                        Button("Enregistrer comme favori", systemImage: "star", action: onSaveAsFavorite)
                            .accessibilityIdentifier("meals.action.favorite")
                        Button("Supprimer le repas", systemImage: "trash", role: .destructive, action: onDelete)
                            .accessibilityIdentifier("meals.action.delete")
                    } label: {
                        // Rond de 36 pt dessiné, zone touchable de 44 pt.
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.textPrimary)
                            .frame(width: 36, height: 36)
                            .background(.fillSecondary, in: .circle)
                            .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel(Text("Actions du repas"))
                    .accessibilityHint(Text(meal.mealType.title))
                    .accessibilityIdentifier("meals.menu.\(meal.mealType.rawValue)")
                }
            }
            // La zone de 44 pt du menu déborde de 4 pt autour du rond : marges réduites d'autant.
            .padding(.top, 10)
            .padding(.bottom, 0)
            .padding(.leading, Spacing.md)
            .padding(.trailing, Spacing.md - Spacing.xxs)

            ForEach(Array(meal.lines.enumerated()), id: \.element.id) { index, line in
                if index > 0 {
                    Divider()
                        .overlay(Color.borderSeparator)
                        .padding(.leading, Spacing.md)
                }
                FoodRow(
                    name: line.foodName.localized,
                    detail: MealLineDetail(line: line).text,
                    energy: Text("\(NutritionFormat.kcal(line.values.kcal)) kcal", comment: "Énergie, en kilocalories."),
                    ciqualCode: line.ciqualCode
                )
            }
        }
        .padding(.bottom, Spacing.xxs)
        .card(padding: 0)
        // Conteneur : son identifiant ne remplace pas ceux des chiffres et des lignes qu'il contient.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meals.card.\(meal.mealType.rawValue)")
    }
}

// Détail d'une ligne : « 60 g », ou « 1 banane moyenne · 118 g » pour une ligne saisie en unités.
struct MealLineDetail {
    let line: MealLine

    var text: Text {
        QuantityText.text(grams: line.quantityG, portionLabel: line.portion?.label, count: line.portion?.count)
    }
}

// Quantité d'une ligne : « 60 g », « 1 œuf moyen · 50 g » ou « 2 × 1 œuf moyen · 100 g » (forme sans accord).
enum QuantityText {
    static func text(grams: Decimal, portionLabel: LocalizedName?, count: Decimal?) -> Text {
        let gramsText = NutritionFormat.grams(grams)
        guard let portionLabel, let count else {
            return Text("\(gramsText) g", comment: "Quantité en grammes.")
        }
        let label = PortionText.label(portionLabel.localized, count: count)
        return Text("\(label) · \(gramsText) g", comment: "Ligne en unités : libellé de l'unité · grammes.")
    }
}

// Type de repas encore vide ce jour-là : carte en pointillés et bouton « Ajouter ».
private struct EmptyMealCard: View {
    let mealType: MealType
    let add: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.sm))
        layout {
            VStack(alignment: .leading, spacing: 0) {
                Text(mealType.title)
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                Text("Rien pour l'instant")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button(action: add) {
                Label("Ajouter", systemImage: "plus")
            }
            .buttonStyle(.secondaryAction)
            .fixedSize()
            .accessibilityHint(Text(mealType.title))
            .accessibilityIdentifier("meals.empty.\(mealType.rawValue).add")
        }
        .padding(Spacing.md)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Color.textTertiary, style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
        }
    }
}

#if DEBUG
#Preview("Meals, light") {
    let session = SessionStore.preview()
    MealsView(viewModel: MealsViewModel(
        mealService: MealService(apiClient: .preview),
        foodService: FoodService(apiClient: .preview),
        favoriteService: FavoriteMealService(apiClient: .preview),
        session: session
    ))
    .environment(session)
}

#Preview("Meals, dark") {
    let session = SessionStore.preview()
    MealsView(viewModel: MealsViewModel(
        mealService: MealService(apiClient: .preview),
        foodService: FoodService(apiClient: .preview),
        favoriteService: FavoriteMealService(apiClient: .preview),
        session: session
    ))
    .environment(session)
    .preferredColorScheme(.dark)
}
#endif
