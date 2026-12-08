import SwiftUI

// Recherche d'un aliment (Figma Food search 24:409) : champ, pastilles « Tous » et « Mes aliments » (décision Q5),
// avertissement RG51, interrupteur des incompatibles et nombre de masqués, résultats « Pour 100 g » avec badges,
// pages au défilement. Une ligne ouvre la fiche (Food detail), poussée par l'éditeur dans sa pile de navigation.
// « Créer un aliment personnalisé » ouvre le formulaire (Custom food), après les résultats comme dans Figma.
// Écarts : « Récents » et « Base CIQUAL » absents ; l'interrupteur est au-dessus des résultats (la liste se charge au
// défilement).
struct FoodSearchView: View {
    @State private var viewModel: FoodSearchViewModel
    @State private var isSearchPresented = false
    @State private var hasFocusedOnce = false
    @FocusState private var searchFocused: Bool
    private let onOpen: (FoodSummary) -> Void
    private let onCreateFood: (() -> Void)?

    init(viewModel: FoodSearchViewModel, onOpen: @escaping (FoodSummary) -> Void, onCreateFood: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onOpen = onOpen
        self.onCreateFood = onCreateFood
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                FilterBar(selection: $viewModel.filter)
                GenericFoodNotice()
                incompatibleCard
                textHint
                results
                if let onCreateFood {
                    Button {
                        searchFocused = false
                        isSearchPresented = false
                        onCreateFood()
                    } label: {
                        Label("Créer un aliment personnalisé", systemImage: "plus")
                            .font(AppFont.body)
                            .foregroundStyle(.textTint)
                            .frame(maxWidth: .infinity, minHeight: Metrics.fieldHeight, alignment: .leading)
                            .padding(.horizontal, Spacing.md)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .card(padding: 0)
                    .accessibilityIdentifier("search.createFood")
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.bgGrouped)
        .navigationTitle("Ajouter un aliment")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $viewModel.text, isPresented: $isSearchPresented, placement: .navigationBarDrawer(displayMode: .always))
        .searchFocused($searchFocused)
        .onSubmit(of: .search) {
            Task { await viewModel.searchNow() }
        }
        .task {
            // Le champ prend le focus à la première ouverture, une fois la poussée finie ; pas au retour de la fiche.
            guard !hasFocusedOnce else { return }
            hasFocusedOnce = true
            try? await Task.sleep(for: .milliseconds(450))
            isSearchPresented = true
            searchFocused = true
        }
    }

    // « Afficher les incompatibles » (RG21), puis le nombre d'aliments masqués (texte de Figma adapté).
    private var incompatibleCard: some View {
        @Bindable var viewModel = viewModel
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            Toggle(isOn: $viewModel.includeIncompatible) {
                Text("Afficher les incompatibles")
                    .font(AppFont.body)
                    .foregroundStyle(.textPrimary)
            }
            .tint(.accentDefault)
            .padding(.horizontal, Spacing.md)
            .frame(minHeight: Metrics.fieldHeight)
            .card(padding: 0)
            .accessibilityIdentifier("search.includeIncompatible")

            if let count = viewModel.incompatibleCount, case .loaded = viewModel.state {
                HiddenCountText(count: count, text: viewModel.searchedText, shown: viewModel.includeIncompatible)
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Spacing.xxs)
                    .accessibilityIdentifier("search.hiddenCount")
            }
        }
    }

    @ViewBuilder
    private var textHint: some View {
        switch viewModel.textProblem {
        case .tooShort:
            Text("Tape au moins 2 caractères.")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
        case .tooLong:
            Text("La recherche compte 100 caractères au plus.")
                .font(AppFont.footnote)
                .foregroundStyle(.statusDangerText)
                .accessibilityIdentifier("search.tooLong")
        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var results: some View {
        switch viewModel.state {
        case .idle:
            EmptyView()
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 120)
        case .failed(let error):
            ErrorBanner(error: error)
        case .loaded(let foods) where foods.isEmpty:
            ContentUnavailableView.search(text: viewModel.searchedText)
        case .loaded(let foods):
            LazyVStack(spacing: 0) {
                ForEach(Array(foods.enumerated()), id: \.element.id) { index, food in
                    if index > 0 {
                        Divider()
                            .overlay(Color.borderSeparator)
                            .padding(.leading, Spacing.md)
                    }
                    Button {
                        // La recherche active resterait au-dessus de la fiche : on la ferme, le texte reste.
                        searchFocused = false
                        isSearchPresented = false
                        onOpen(food)
                    } label: {
                        FoodRow(
                            name: food.name.localized,
                            detail: Text("Pour 100 g"),
                            energy: Text("\(NutritionFormat.kcal(food.per100g.kcal)) kcal", comment: "Énergie, en kilocalories."),
                            ciqualCode: food.ciqualCode,
                            badges: CompatibilityBadge.badges(for: food.compatibility).map(\.chip)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("search.result.\(index)")
                    .onAppear { viewModel.loadMoreIfNeeded(after: food) }
                }
                if viewModel.isLoadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: Metrics.fieldHeight)
                }
            }
            .card(padding: 0)
            if let error = viewModel.loadMoreError {
                ErrorBanner(error: error)
                Button("Réessayer") {
                    Task { await viewModel.retryLoadMore() }
                }
                .buttonStyle(.secondaryAction)
            }
        }
    }
}

// « Aucun aliment masqué pour « pain » avec ton profil. » (Figma), au singulier et au pluriel ;
// interrupteur allumé : combien d'incompatibles sont affichés avec un badge.
private struct HiddenCountText: View {
    let count: Int
    let text: String
    let shown: Bool

    var body: some View {
        if count == 0 {
            Text("Aucun aliment masqué pour « \(text) » avec ton profil.", comment: "Recherche : aucun aliment incompatible pour ce texte.")
        } else if shown {
            if count == 1 {
                Text("1 aliment incompatible affiché pour « \(text) », signalé par un badge.", comment: "Recherche, interrupteur allumé : un aliment incompatible affiché.")
            } else {
                Text("\(count) aliments incompatibles affichés pour « \(text) », signalés par un badge.", comment: "Recherche, interrupteur allumé : nombre d'aliments incompatibles affichés.")
            }
        } else if count == 1 {
            Text("1 aliment masqué pour « \(text) » avec ton profil.", comment: "Recherche : un aliment incompatible masqué (RG21).")
        } else {
            Text("\(count) aliments masqués pour « \(text) » avec ton profil.", comment: "Recherche : nombre d'aliments incompatibles masqués (RG21).")
        }
    }
}

// Pastilles « Tous » et « Mes aliments » (Filter Pill), défilables en grande taille de texte.
private struct FilterBar: View {
    @Binding var selection: FoodSearchFilter

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: Spacing.xs) {
                HStack(spacing: Spacing.xs) {
                    ForEach(FoodSearchFilter.allCases) { filter in
                        FilterPill(Text(filter.title), isSelected: selection == filter) {
                            selection = filter
                        }
                        .accessibilityIdentifier("search.filter.\(filter == .all ? "all" : "mine")")
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}
