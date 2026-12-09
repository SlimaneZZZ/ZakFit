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
    // Feuille « Photo d'un plat » (UC16), ouverte par le bouton « Photo » d'un nouveau repas.
    @State private var photoProposal: MealPhotoViewModel?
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
                    if !viewModel.removedArchivedFoods.isEmpty {
                        RemovedFoodsNotice(
                            text: Text("Retiré du favori, car archivé : \(viewModel.removedArchivedFoods.listText).", comment: "Repas depuis un favori : aliments archivés retirés (RG22)."),
                            identifier: "editor.archivedNotice"
                        )
                    }
                    if !viewModel.removedDeletedFoods.isEmpty {
                        RemovedFoodsNotice(
                            text: Text("Retiré du repas, car tu l'as supprimé : \(viewModel.removedDeletedFoods.listText).", comment: "Éditeur de repas : lignes d'un aliment personnalisé supprimé pendant la saisie, retirées du brouillon."),
                            identifier: "editor.deletedNotice"
                        )
                    }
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
                    FoodSearchView(
                        viewModel: search,
                        onOpen: { food in
                            path.append(.detail(viewModel.makeFoodDetail(for: food)))
                        },
                        onCreateFood: {
                            path.append(.customFood(viewModel.makeCustomFoodForm()))
                        }
                    )
                case .detail(let detail):
                    FoodDetailView(
                        viewModel: detail,
                        confirmTitle: viewModel.mealType.addTitle,
                        onConfirm: { food, quantity in
                            viewModel.addLine(food: food, quantity: quantity)
                            path = []
                        },
                        onDeleted: {
                            // Aliment personnalisé supprimé ou archivé : ses lignes ajoutées quittent le brouillon,
                            // puis retour à la recherche, relancée sans lui.
                            viewModel.foodWasDeleted(id: detail.foodID, name: detail.food?.name ?? detail.previewName)
                            path.removeLast()
                            if case .search(let search)? = path.last {
                                Task { await search.searchNow() }
                            }
                        }
                    )
                case .customFood(let form):
                    // Après la création, la fiche du nouvel aliment remplace le formulaire, pour l'ajouter au repas.
                    CustomFoodFormView(viewModel: form) { food in
                        path.removeLast()
                        path.append(.detail(viewModel.makeFoodDetail(for: food)))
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
            .sheet(item: $photoProposal) { proposal in
                MealPhotoView(viewModel: proposal, confirmTitle: viewModel.mealType.addTitle) { choices in
                    // Les lignes choisies rejoignent le brouillon ; rien n'est enregistré avant « Enregistrer ».
                    viewModel.addPhotoLines(choices)
                    photoProposal = nil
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
                            ScaledPictogramView(.calendar, size: 32, relativeTo: .body)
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
            addButtons
        }
        .card(padding: 0)
    }

    // « Ajouter un aliment » et, pour un nouveau repas quand l'analyse est possible (US17), « Photo » à côté.
    private var addButtons: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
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
            if viewModel.offersPhoto {
                Divider()
                    .overlay(Color.borderSeparator)
                Button {
                    photoProposal = viewModel.makePhotoProposal()
                } label: {
                    Label(String(localized: "Photo", comment: "Éditeur de repas : ouvre l'analyse d'une photo du plat."), systemImage: "camera")
                        .font(AppFont.body)
                        .foregroundStyle(.textTint)
                        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: Metrics.fieldHeight, alignment: .leading)
                        .padding(.horizontal, Spacing.md)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.canUsePhoto)
                .accessibilityLabel(Text("Ajouter depuis une photo", comment: "Éditeur de repas : bouton Photo (VoiceOver)."))
                .accessibilityIdentifier("editor.photo")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// Aliments retirés du brouillon, et signalés : archivés depuis l'enregistrement du favori (RG22), ou supprimés
// depuis leur fiche pendant la saisie.
private struct RemovedFoodsNotice: View {
    let text: Text
    let identifier: String

    var body: some View {
        Label {
            text
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "archivebox")
        }
        .font(AppFont.footnote)
        .foregroundStyle(.statusWarningText)
        .padding(Spacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.statusWarningSoft, in: .rect(cornerRadius: Radius.banner, style: .continuous))
        .accessibilityIdentifier(identifier)
    }
}

private extension [LocalizedName] {
    // « Banane et Biscuit four », dans la langue de l'app.
    var listText: String { map(\.localized).formatted(.list(type: .and)) }
}

// Écrans poussés par l'éditeur.
private enum EditorRoute: Hashable {
    case search(FoodSearchViewModel)
    case detail(FoodDetailViewModel)
    case customFood(CustomFoodFormViewModel)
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
