import SwiftUI

// Éditeur d'un repas en feuille (Figma Meal editor 24:284) : type, jour, aliments en grammes ou en unités,
// total en direct ; création ou modification d'un repas enregistré.
// Pas d'heure (décision Q1) ni d'interrupteur « favori » (décision Q10).
struct MealEditorView: View {
    @State private var viewModel: MealEditorViewModel
    // Pile de l'éditeur : recherche, puis fiche. « Ajouter au … » revient d'un coup à l'éditeur.
    @State private var path: [EditorRoute] = []
    @State private var showsDatePicker = false
    // Fiche de la ligne touchée, pour modifier sa quantité ou la retirer.
    @State private var lineDetail: LineDetail?
    // « Fermer » sur un brouillon modifié : confirmation avant de le perdre (décision D1).
    @State private var confirmsDiscard = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(viewModel: MealEditorViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    MealTypePicker(selection: $viewModel.mealType)
                    whenCard
                    Text("Aliments")
                        .font(AppFont.headline)
                        .foregroundStyle(.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    linesCard
                    NutritionTotalCard(title: Text("Total du repas"), totals: viewModel.totals)
                        .accessibilityIdentifier("editor.total")
                    if let error = viewModel.error {
                        ErrorBanner(error: error)
                    }
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.md)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(.bgGrouped)
            .navigationTitle(Text(viewModel.mealType.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") {
                        if viewModel.hasChanges {
                            confirmsDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(viewModel.isSaving)
                    .accessibilityIdentifier("editor.close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSaving {
                        ProgressView()
                    } else {
                        Button("Enregistrer", systemImage: "checkmark") {
                            Task {
                                if await viewModel.save() { dismiss() }
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.accentDefault)
                        .disabled(!viewModel.canSave)
                        .accessibilityIdentifier("editor.save")
                    }
                }
            }
            .navigationDestination(for: EditorRoute.self) { route in
                switch route {
                case .search(let search):
                    FoodSearchView(viewModel: search) { food in
                        path.append(.detail(viewModel.makeFoodDetail(for: food)))
                    }
                case .detail(let detail):
                    FoodDetailView(viewModel: detail, confirmTitle: viewModel.mealType.addTitle) { food, quantity in
                        viewModel.addLine(food: food, quantity: quantity)
                        path = []
                    }
                }
            }
            .sheet(item: $lineDetail) { item in
                NavigationStack {
                    FoodDetailView(
                        viewModel: item.detail,
                        confirmTitle: LocalizedStringResource("Enregistrer"),
                        onConfirm: { food, quantity in
                            viewModel.setQuantity(quantity, forLine: item.lineID, food: food)
                            lineDetail = nil
                        },
                        onRemove: {
                            viewModel.removeLine(id: item.lineID)
                            lineDetail = nil
                        }
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Fermer", systemImage: "xmark") { lineDetail = nil }
                        }
                    }
                }
            }
        }
        .alert(Text("Abandonner ce repas ?"), isPresented: $confirmsDiscard) {
            Button("Continuer la saisie", role: .cancel) {}
                .accessibilityIdentifier("editor.keepEditing")
            Button("Abandonner", role: .destructive) { dismiss() }
                .accessibilityIdentifier("editor.discard")
        }
        // Le brouillon n'est gardé qu'en mémoire (Q8) : pas de fermeture par glissement s'il a changé.
        .interactiveDismissDisabled(viewModel.hasChanges || viewModel.isSaving)
    }

    // « Quand » : aujourd'hui ou un jour passé, jamais un jour futur (RG23).
    private var whenChevron: some View {
        Image(systemName: "chevron.right")
            .font(AppFont.footnote.weight(.semibold))
            .foregroundStyle(.textTertiary)
            .rotationEffect(.degrees(showsDatePicker ? 90 : 0))
            .accessibilityHidden(true)
    }

    private var whenCard: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation { showsDatePicker.toggle() }
            } label: {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        // Grande taille de texte : « Quand » au-dessus du jour, sans mot coupé.
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            Text("Quand")
                                .foregroundStyle(.textPrimary)
                            HStack(spacing: Spacing.xs) {
                                DayLabel(day: viewModel.eatenOn, today: viewModel.today)
                                    .foregroundStyle(.textSecondary)
                                Spacer(minLength: Spacing.xs)
                                whenChevron
                            }
                        }
                        .padding(.vertical, Spacing.sm)
                    } else {
                        HStack(spacing: Spacing.sm) {
                            Image(systemName: "clock")
                                .foregroundStyle(.accentStrong)
                                .frame(width: 32, height: 32)
                                .background(.accentSoft, in: .rect(cornerRadius: 10, style: .continuous))
                                .accessibilityHidden(true)
                            Text("Quand")
                                .foregroundStyle(.textPrimary)
                            Spacer(minLength: Spacing.xs)
                            DayLabel(day: viewModel.eatenOn, today: viewModel.today)
                                .foregroundStyle(.textSecondary)
                                .multilineTextAlignment(.trailing)
                            whenChevron
                        }
                    }
                }
                .font(AppFont.body)
                .padding(.horizontal, Spacing.md)
                .frame(minHeight: Metrics.fieldHeight)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("editor.when")

            if showsDatePicker {
                DatePicker(
                    "Quand",
                    selection: Binding(
                        get: { viewModel.eatenOn.noon(in: .current) },
                        set: { viewModel.setDay(LocalDate($0, in: .current)) }
                    ),
                    in: ...viewModel.today.noon(in: .current),
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(.accentDefault)
                .padding(.horizontal, Spacing.xs)
            }
        }
        .card(padding: 0)
    }

    private var linesCard: some View {
        VStack(spacing: 0) {
            ForEach(viewModel.lines) { line in
                Button {
                    lineDetail = LineDetail(lineID: line.id, detail: viewModel.makeFoodDetail(for: line))
                } label: {
                    FoodRow(
                        name: line.name.localized,
                        detail: QuantityText.text(grams: line.grams, portionLabel: line.portionLabel, count: line.unitCount),
                        energy: Text("\(NutritionFormat.kcal(line.values.kcal)) kcal", comment: "Énergie, en kilocalories."),
                        ciqualCode: line.ciqualCode
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("editor.line.\(line.foodID.uuidString)")
                Divider()
                    .overlay(Color.borderSeparator)
                    .padding(.leading, Spacing.md)
            }
            Button {
                path = [.search(viewModel.makeFoodSearch())]
            } label: {
                Label("Ajouter un aliment", systemImage: "plus")
                    .font(AppFont.body)
                    .foregroundStyle(.textTint)
                    .frame(maxWidth: .infinity, minHeight: Metrics.fieldHeight, alignment: .leading)
                    .padding(.horizontal, Spacing.md)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.canAddLine)
            .accessibilityIdentifier("editor.addFood")
        }
        .card(padding: 0)
    }
}

// Écrans poussés par l'éditeur.
private enum EditorRoute: Hashable {
    case search(FoodSearchViewModel)
    case detail(FoodDetailViewModel)
}

// Ligne en cours de modification et sa fiche.
private struct LineDetail: Identifiable {
    let lineID: UUID
    let detail: FoodDetailViewModel

    var id: UUID { lineID }
}

// Les 4 types de repas en capsules (Filter Pill), défilables en grande taille de texte.
private struct MealTypePicker: View {
    @Binding var selection: MealType

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: Spacing.xs) {
                    HStack(spacing: Spacing.xs) {
                        ForEach(MealType.allCases) { type in
                            FilterPill(Text(type.title), isSelected: selection == type) {
                                selection = type
                            }
                            .id(type)
                            .accessibilityIdentifier("editor.type.\(type.rawValue)")
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            // Le type choisi reste visible, même au bout de la rangée (« Collation »).
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .onChange(of: selection) { _, type in
                withAnimation { proxy.scrollTo(type, anchor: .center) }
            }
        }
    }
}
