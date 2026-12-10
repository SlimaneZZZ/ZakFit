import SwiftUI

// Fiche d'un aliment (Figma Food detail 24:506, sombre 32:288) : illustration, nom, source, puces, quantité en grammes
// ou en unités avec − et +, valeurs pour la quantité, avertissement RG51, bouton « Ajouter au <repas> ».
// Poussée depuis la recherche, ou présentée en feuille pour modifier une ligne de l'éditeur.
struct FoodDetailView: View {
    @State private var viewModel: FoodDetailViewModel
    private let confirmTitle: LocalizedStringResource
    private let onConfirm: (FoodDetail, LineQuantity) -> Void
    private let onRemove: (() -> Void)?
    // Aliment personnalisé supprimé ou archivé depuis la fiche : l'appelant la ferme.
    private let onDeleted: (() -> Void)?
    @State private var confirmsDeletion = false
    @FocusState private var gramsFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        viewModel: FoodDetailViewModel,
        confirmTitle: LocalizedStringResource,
        onConfirm: @escaping (FoodDetail, LineQuantity) -> Void,
        onRemove: (() -> Void)? = nil,
        onDeleted: (() -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.confirmTitle = confirmTitle
        self.onConfirm = onConfirm
        self.onRemove = onRemove
        self.onDeleted = onDeleted
    }

    // Aux tailles d'accessibilité, les boutons défilent avec le contenu au lieu de manger l'écran.
    private var actionsInContent: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                header
                switch viewModel.state {
                case .idle, .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 160)
                case .failed(let error):
                    ErrorBanner(error: error)
                    Button("Réessayer") {
                        Task { await viewModel.load() }
                    }
                    .buttonStyle(.secondaryAction)
                case .loaded(let food):
                    loaded(food)
                }
                if actionsInContent {
                    actions
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.bgGrouped)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaBar(edge: .bottom) {
            if !actionsInContent {
                actions
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.bottom, Spacing.xs)
                    .frame(maxWidth: 640)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { gramsFocused = false }
            }
        }
        .task {
            if viewModel.food == nil { await viewModel.load() }
        }
        // Suppression d'un aliment personnalisé (RG22) : confirmation, puis le résultat (supprimé ou archivé).
        .alert(Text("Supprimer cet aliment ?"), isPresented: $confirmsDeletion) {
            Button("Annuler", role: .cancel) {}
                .accessibilityIdentifier("detail.cancelDeleteFood")
            Button("Supprimer", role: .destructive) {
                Task { await viewModel.deleteFood() }
            }
            .accessibilityIdentifier("detail.confirmDeleteFood")
        } message: {
            Text("S'il sert déjà à un repas ou à un favori, il sera archivé : ces repas restent lisibles, mais il ne s'ajoute plus.")
        }
        .alert(
            deletionTitle,
            isPresented: Binding(
                get: { viewModel.deletionOutcome != nil },
                set: { isPresented in if !isPresented { viewModel.acknowledgeDeletion() } }
            ),
            presenting: viewModel.deletionOutcome
        ) { _ in
            Button("OK") {
                viewModel.acknowledgeDeletion()
                onDeleted?()
            }
                .accessibilityIdentifier("detail.deletedOK")
        } message: { outcome in
            switch outcome {
            case .deleted:
                Text("Il n'apparaît plus dans « Mes aliments ».")
            case .archived:
                Text("Il sert déjà à un repas ou à un favori : il est archivé. Il disparaît de la recherche, l'historique reste lisible.")
            }
        }
    }

    private var deletionTitle: Text {
        viewModel.deletionOutcome == .archived ? Text("Aliment archivé") : Text("Aliment supprimé")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            FoodPicture(ciqualCode: viewModel.food?.ciqualCode ?? viewModel.previewCiqualCode, size: 88)
            Text(verbatim: (viewModel.food?.name ?? viewModel.previewName).localized)
                .font(AppFont.title1)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("detail.name")
            if let food = viewModel.food {
                Group {
                    if food.isCustom {
                        Text("Aliment personnalisé · visible par toi seul")
                    } else {
                        Text("Base CIQUAL 2025 · aliment générique")
                    }
                }
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func loaded(_ food: FoodDetail) -> some View {
        let chips = viewModel.chips
        if !chips.isEmpty {
            ChipFlow(spacing: Spacing.xs) {
                ForEach(chips) { chip in
                    AllergenChip(chip)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("detail.chips")
        }
        quantityCard(food)
        if let grams = viewModel.grams, let totals = viewModel.totals {
            NutritionDetailCard(
                title: Text("Pour \(NutritionFormat.grams(grams)) g", comment: "Valeurs pour la quantité choisie."),
                totals: totals
            )
            .accessibilityIdentifier("detail.totals")
        }
        GenericFoodNotice()
    }

    private func quantityCard(_ food: FoodDetail) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("Quantité")
                .font(AppFont.headline)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if !food.portions.isEmpty {
                Picker("Saisie", selection: Binding(get: { viewModel.mode }, set: { viewModel.setMode($0) })) {
                    Text("Grammes").tag(FoodQuantityMode.grams)
                    Text("Unités").tag(FoodQuantityMode.units)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("detail.mode")
                if viewModel.mode == .units, food.portions.count > 1 {
                    // Libellé de l'unité choisie, mis en page par SwiftUI seul : il passe à la ligne sans être rogné.
                    // Le menu est posé par-dessus, transparent : la taille de son libellé ne décide plus de la hauteur.
                    HStack(spacing: Spacing.xs) {
                        Text(verbatim: viewModel.selectedPortion.map(Self.portionTitle) ?? "")
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(AppFont.footnote.weight(.semibold))
                    }
                    .font(AppFont.body)
                    .foregroundStyle(.textTint)
                    .padding(.vertical, Spacing.xxs)
                    .frame(minHeight: Metrics.minTapTarget)
                    .accessibilityHidden(true)
                    .overlay {
                        Menu {
                            Picker("Unité", selection: Binding(
                                get: { viewModel.selectedPortion?.id ?? food.portions[0].id },
                                set: { viewModel.selectPortion(id: $0) }
                            )) {
                                ForEach(food.portions) { portion in
                                    Text(verbatim: Self.portionTitle(portion))
                                        .tag(portion.id)
                                }
                            }
                        } label: {
                            Color.clear
                                .contentShape(.rect)
                        }
                        .accessibilityLabel(Text("Unité"))
                        .accessibilityValue(Text(verbatim: viewModel.selectedPortion.map(Self.portionTitle) ?? ""))
                        .accessibilityIdentifier("detail.portion")
                    }
                }
            }
            HStack(spacing: Spacing.sm) {
                StepButton(systemImage: "minus", label: Text("Moins"), prominent: false) {
                    viewModel.decrement()
                }
                .disabled(!viewModel.canDecrement)
                .accessibilityIdentifier("detail.decrement")
                quantityCenter
                    .frame(maxWidth: .infinity)
                StepButton(systemImage: "plus", label: Text("Plus"), prominent: true) {
                    viewModel.increment()
                }
                .disabled(!viewModel.canIncrement)
                .accessibilityIdentifier("detail.increment")
            }
            if viewModel.grams == nil {
                Text("Entre 1 et 5 000 g.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.statusDangerText)
            }
        }
        .card()
    }

    // « 1 tranche de pain de mie (25 g) ».
    private static func portionTitle(_ portion: FoodPortion) -> String {
        "\(portion.label.localized) (\(NutritionFormat.grams(portion.grams)) g)"
    }

    @ViewBuilder
    private var quantityCenter: some View {
        switch viewModel.mode {
        case .grams:
            @Bindable var viewModel = viewModel
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
                TextField("Grammes", text: $viewModel.gramsText)
                    .keyboardType(.decimalPad)
                    .focused($gramsFocused)
                    .multilineTextAlignment(.trailing)
                    .font(AppFont.headline)
                    .monospacedDigit()
                    .fixedSize()
                    .accessibilityIdentifier("detail.grams")
                Text(verbatim: "g")
                    .font(AppFont.headline)
                    .foregroundStyle(.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Spacing.sm)
            .frame(minHeight: 44)
            .background(.fillSecondary, in: .rect(cornerRadius: Radius.field, style: .continuous))
        case .units:
            VStack(spacing: 0) {
                if let portion = viewModel.selectedPortion {
                    Text(verbatim: PortionText.label(portion.label.localized, count: viewModel.unitCount))
                        .font(AppFont.headline)
                        .foregroundStyle(.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("detail.units")
                }
                if let grams = viewModel.grams {
                    Text("soit \(NutritionFormat.grams(grams)) g", comment: "Grammes d'une quantité saisie en unités.")
                        .font(AppFont.caption)
                        .foregroundStyle(.textSecondary)
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var actions: some View {
        VStack(spacing: Spacing.xs) {
            Button {
                guard let food = viewModel.food, let quantity = viewModel.quantity else { return }
                gramsFocused = false
                onConfirm(food, quantity)
            } label: {
                Text(confirmTitle)
            }
            .buttonStyle(.primaryAction)
            .disabled(viewModel.food == nil || viewModel.quantity == nil)
            .accessibilityIdentifier("detail.confirm")

            if let onRemove {
                Button("Retirer du repas", role: .destructive) {
                    onRemove()
                }
                .buttonStyle(.destructiveAction)
                .accessibilityIdentifier("detail.remove")
            }

            if viewModel.canDelete {
                if let error = viewModel.deletionError {
                    ErrorBanner(error: error)
                }
                Button("Supprimer cet aliment", role: .destructive) {
                    gramsFocused = false
                    confirmsDeletion = true
                }
                .buttonStyle(.destructiveAction)
                .disabled(viewModel.isDeleting)
                .accessibilityIdentifier("detail.deleteFood")
            }
        }
    }
}

// Bouton rond − ou + de la carte « Quantité » (le + en orange, comme dans Figma).
private struct StepButton: View {
    let systemImage: String
    let label: Text
    let prominent: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(prominent ? Color.textOnAccent : Color.textPrimary)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(prominent ? .regular.tint(.accentDefault).interactive() : .regular.interactive(), in: .circle)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(label)
        .buttonRepeatBehavior(.enabled)
    }
}

// Avertissement RG51, toujours visible dans la recherche et la fiche.
struct GenericFoodNotice: View {
    var body: some View {
        Label {
            Text("Informations indicatives pour un aliment générique. Vérifie toujours la liste des ingrédients du produit.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle")
                .foregroundStyle(.iconSecondary)
        }
        .font(AppFont.footnote)
        .foregroundStyle(.textSecondary)
        .accessibilityIdentifier("notice.rg51")
    }
}

#if DEBUG
#Preview("Food detail, light") {
    FoodDetailPreview()
}

#Preview("Food detail, dark") {
    FoodDetailPreview()
        .preferredColorScheme(.dark)
}

private struct FoodDetailPreview: View {
    var body: some View {
        let session = SessionStore.preview()
        // Pendant la visite, la fiche d'un aliment n'est pas lue : l'aperçu montre l'état d'erreur.
        let food = SampleCatalog.wholemealBread
        NavigationStack {
            FoodDetailView(
                viewModel: FoodDetailViewModel(
                    foodID: food.id,
                    name: food.name,
                    ciqualCode: food.ciqualCode,
                    service: FoodService(apiClient: .preview),
                    session: session
                ),
                confirmTitle: MealType.lunch.addTitle,
                onConfirm: { _, _ in }
            )
        }
    }
}
#endif
