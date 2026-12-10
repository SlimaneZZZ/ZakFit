import SwiftUI

// Nouvelle séance ou modification, en feuille (Figma 27:713) : type, date, durée, calories facultatives,
// et l'estimation de l'API quand les calories sont laissées vides (RG31). Sans accord santé ou sans pesée,
// la carte d'estimation devient un message (RG10).
struct ActivityEditorView: View {
    private enum Field: Hashable {
        case duration
        case kcal
    }

    @State private var viewModel: ActivityEditorViewModel
    @State private var path: [ActivityEditorRoute] = []
    @State private var confirmsDiscard = false
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(viewModel: ActivityEditorViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    typeAndDateCard
                    if let error = viewModel.categoriesError {
                        ErrorBanner(error: error)
                    }
                    if let type = viewModel.type {
                        TypeChips(category: viewModel.category, type: type)
                    }
                    if viewModel.isInFuture {
                        Label {
                            Text("La date ne peut pas être dans le futur.")
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "exclamationmark.circle")
                        }
                        .font(AppFont.footnote)
                        .foregroundStyle(.statusDangerText)
                        .accessibilityIdentifier("activityEditor.futureError")
                    }
                    durationField
                    kcalField
                    estimateCard
                    if let error = viewModel.error {
                        ErrorBanner(error: error)
                    }
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.md)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(.bgGrouped)
            .navigationTitle(viewModel.isEditing ? Text("Modifier la séance") : Text("Nouvelle séance"))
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
                    .accessibilityIdentifier("activityEditor.close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSaving {
                        ProgressView()
                    } else {
                        Button("Enregistrer", systemImage: "checkmark") {
                            focus = nil
                            Task {
                                if await viewModel.save() { dismiss() }
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.accentDefault)
                        .disabled(!viewModel.canSave)
                        .accessibilityIdentifier("activityEditor.save")
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("OK") { focus = nil }
                }
            }
            .navigationDestination(for: ActivityEditorRoute.self) { route in
                switch route {
                case .typePicker:
                    ActivityTypePicker(
                        categories: viewModel.categories,
                        selectedID: viewModel.type?.id
                    ) { type in
                        viewModel.selectType(type)
                        path = []
                    }
                }
            }
            .task { await viewModel.loadCategoriesIfNeeded() }
            // Petite attente : on n'interroge l'API qu'une fois la frappe posée. Une nouvelle frappe annule
            // la tâche précédente, et son Task.sleep lève une erreur : rien n'est envoyé.
            .task(id: viewModel.estimateKey) {
                do {
                    try await Task.sleep(for: .milliseconds(350))
                    await viewModel.refreshEstimate()
                } catch {}
            }
        }
        .alert(Text("Abandonner cette séance ?"), isPresented: $confirmsDiscard) {
            Button("Continuer la saisie", role: .cancel) {}
                .accessibilityIdentifier("activityEditor.keepEditing")
            Button("Abandonner", role: .destructive) { dismiss() }
                .accessibilityIdentifier("activityEditor.discard")
        }
        .interactiveDismissDisabled(viewModel.hasChanges || viewModel.isSaving)
    }

    // Lignes « Type » et « Date » (27:713). Le début ne peut pas être dans le futur (RG30).
    private var typeAndDateCard: some View {
        VStack(spacing: 0) {
            Button {
                path = [.typePicker]
            } label: {
                EditorRow(pictogram: .activity, title: Text("Type")) {
                    if let name = viewModel.typeName {
                        Text(verbatim: name.localized)
                            .foregroundStyle(.textSecondary)
                    } else {
                        Text("Choisir")
                            .foregroundStyle(.textTint)
                    }
                    Image(systemName: "chevron.right")
                        .font(AppFont.footnote.weight(.semibold))
                        .foregroundStyle(.textTertiary)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .disabled(viewModel.categories.isEmpty)
            .accessibilityIdentifier("activityEditor.type")

            Divider()
                .overlay(Color.borderSeparator)
                .padding(.leading, Spacing.md)

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("Date")
                        .font(AppFont.body)
                        .foregroundStyle(.textPrimary)
                    datePicker
                }
                .padding(Spacing.md)
            } else {
                EditorRow(pictogram: .calendar, title: Text("Date")) {
                    datePicker
                }
            }
        }
        .card(padding: 0)
    }

    private var datePicker: some View {
        DatePicker(
            "Date",
            selection: $viewModel.performedAt,
            in: ...viewModel.now,
            displayedComponents: [.date, .hourAndMinute]
        )
        .labelsHidden()
        .tint(.accentDefault)
        .accessibilityIdentifier("activityEditor.date")
    }

    private var durationField: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            LabeledField(
                "Durée (minutes)",
                text: $viewModel.durationText,
                prompt: LocalizedStringResource("45", comment: "Exemple de durée dans le champ, en minutes."),
                systemImage: "clock",
                errorMessage: viewModel.isDurationInvalid
                    ? LocalizedStringResource("De 1 à 600 minutes.", comment: "Erreur : durée hors bornes (RG30).")
                    : nil,
                focus: $focus,
                equals: .duration
            )
            .keyboardType(.numberPad)
            .accessibilityIdentifier("activityEditor.duration")
            if !viewModel.isDurationInvalid {
                Text("De 1 à 600 minutes. La date ne peut pas être dans le futur.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var kcalField: some View {
        LabeledField(
            "Calories (facultatif)",
            text: $viewModel.kcalText,
            prompt: LocalizedStringResource("Laisse vide pour une estimation", comment: "Invite du champ des calories d'une séance."),
            systemImage: "flame",
            errorMessage: viewModel.isKcalInvalid
                ? LocalizedStringResource("De 0 à 5 000 kcal.", comment: "Erreur : calories hors bornes (RG31).")
                : nil,
            focus: $focus,
            equals: .kcal
        )
        .keyboardType(.decimalPad)
        .accessibilityIdentifier("activityEditor.kcal")
    }

    @ViewBuilder
    private var estimateCard: some View {
        switch viewModel.estimate {
        case .none:
            EmptyView()
        case .loading:
            EstimateCard(pictogram: .energy, title: Text("Estimation…"), detail: nil)
                .redacted(reason: .placeholder)
        case .failed(let error):
            ErrorBanner(error: error)
        case .loaded(let estimate):
            EstimateContent(estimate: estimate)
        }
    }
}

private enum ActivityEditorRoute: Hashable {
    case typePicker
}

// Ligne de la carte Type / Date : pictogramme, libellé, valeur à droite.
private struct EditorRow<Value: View>: View {
    let pictogram: Pictogram
    let title: Text
    @ViewBuilder let value: () -> Value
    @ScaledMetric(relativeTo: .body) private var pictogramSize: CGFloat = 32

    var body: some View {
        HStack(spacing: Spacing.sm) {
            PictogramView(pictogram, size: pictogramSize)
            title
                .foregroundStyle(.textPrimary)
                .fixedSize()
            Spacer(minLength: Spacing.xs)
            value()
                .multilineTextAlignment(.trailing)
        }
        .font(AppFont.body)
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: Metrics.fieldHeight)
        .contentShape(.rect)
    }
}

// Puces sous la carte : catégorie, et « Difficile · 9,3 MET ».
private struct TypeChips: View {
    let category: ActivityCategory?
    let type: ActivityType

    var body: some View {
        FlowChips {
            if let category {
                chip(Text(verbatim: category.name.localized))
            }
            chip(Text("\(String(localized: type.difficulty.title)) · \(Self.met(type.met)) MET", comment: "Puce : difficulté · MET du type d'activité."))
        }
    }

    private func chip(_ text: Text) -> some View {
        text
            .font(AppFont.captionEmphasized)
            .foregroundStyle(.textSecondary)
            .padding(.horizontal, Spacing.xs)
            .padding(.vertical, Spacing.xxs)
            .background(.fillSecondary, in: .capsule)
    }

    static func met(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

// Puces les unes à côté des autres, sur deux lignes en grand texte.
private struct FlowChips<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.xs) { content() }
            VStack(alignment: .leading, spacing: Spacing.xs) { content() }
        }
    }
}

// Résultat de POST /activities/estimate : la valeur et sa formule, ou le message de RG10.
private struct EstimateContent: View {
    let estimate: ActivityEstimate

    var body: some View {
        switch estimate.unavailableReason {
        case .noConsent:
            EstimateCard(
                systemImage: "lock",
                title: Text("Pas d'estimation sans ton accord santé"),
                detail: Text("ZakFit n'utilise pas ton poids sans ton accord. Saisis les calories si tu les connais ; sinon, la séance restera sans calories.")
            )
            .accessibilityIdentifier("activityEditor.noConsent")
        case .noWeight:
            EstimateCard(
                pictogram: .scale,
                title: Text("Pas encore d'estimation"),
                detail: Text("Ajoute une pesée dans Objectifs pour estimer les calories de tes séances.")
            )
            .accessibilityIdentifier("activityEditor.noWeight")
        case nil:
            if let kcal = estimate.kcal, let weight = estimate.weightKg {
                EstimateCard(
                    pictogram: .energy,
                    title: Text("Estimation : ≈ \(NutritionFormat.kcal(kcal)) kcal", comment: "Carte d'estimation d'une séance (27:713)."),
                    detail: formula(weight: weight)
                )
                .accessibilityIdentifier("activityEditor.estimate")
            }
        }
    }

    // « (9,3 − 1) MET × 86,4 kg × 0,75 h, avec ta dernière pesée. Affichée « estimé » dans tes séances. »
    private func formula(weight: Decimal) -> Text {
        let met = TypeChips.met(estimate.met)
        let kg = NutritionFormat.grams(weight)
        let hours = (Decimal(estimate.durationMin) / 60).formatted(.number.precision(.fractionLength(0...2)))
        var text = String(localized: "(\(met) − 1) MET × \(kg) kg × \(hours) h, avec ta dernière pesée. Affichée « estimé » dans tes séances.", comment: "Formule de l'estimation : MET, poids, heures (02-formules §6).")
        if estimate.outsideFormulaAgeRange {
            text += " " + String(localized: "Ton âge sort de la plage du Compendium adulte (19 à 59 ans) : l'estimation est indicative.", comment: "Estimation d'une séance hors de 19 à 59 ans (RG12).")
        }
        return Text(verbatim: text)
    }
}

private struct EstimateCard: View {
    private enum Icon {
        case pictogram(Pictogram)
        case symbol(String)
    }

    private let icon: Icon
    let title: Text
    let detail: Text?
    @ScaledMetric(relativeTo: .headline) private var pictogramSize: CGFloat = 28

    // Carte illustrée (estimation, pesée manquante).
    init(pictogram: Pictogram, title: Text, detail: Text?) {
        self.icon = .pictogram(pictogram)
        self.title = title
        self.detail = detail
    }

    // Carte d'état sans pictogramme maison (cadenas : pas d'accord santé).
    init(systemImage: String, title: Text, detail: Text?) {
        self.icon = .symbol(systemImage)
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            switch icon {
            case .pictogram(let pictogram):
                // Ligne de base au trois quarts de l'image : le pictogramme se cale sur la première ligne du titre.
                PictogramView(pictogram, size: pictogramSize)
                    .alignmentGuide(.firstTextBaseline) { $0.height * 0.75 }
            case .symbol(let systemImage):
                Image(systemName: systemImage)
                    .foregroundStyle(.accentStrong)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                title
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                if let detail {
                    detail
                        .font(AppFont.subheadline)
                        .foregroundStyle(.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Spacing.md)
        .background(.accentSoft, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// Choix du type (RG29) : les types non archivés, groupés par catégorie, avec leur difficulté et leur MET.
private struct ActivityTypePicker: View {
    let categories: [ActivityCategory]
    let selectedID: UUID?
    let onSelect: (ActivityType) -> Void
    @State private var searchText = ""

    private var filtered: [ActivityCategory] {
        let text = searchText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return categories }
        return categories.compactMap { category in
            let types = category.types.filter { $0.name.localized.localizedStandardContains(text) }
            guard !types.isEmpty else { return nil }
            return ActivityCategory(id: category.id, code: category.code, name: category.name, types: types)
        }
    }

    var body: some View {
        List {
            ForEach(filtered) { category in
                Section {
                    ForEach(category.types) { type in
                        Button {
                            onSelect(type)
                        } label: {
                            HStack(spacing: Spacing.sm) {
                                ActivityPicture(compendiumCode: type.compendiumCode, categoryCode: category.code)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: type.name.localized)
                                        .font(AppFont.body)
                                        .foregroundStyle(.textPrimary)
                                    Text("\(String(localized: type.difficulty.title)) · \(TypeChips.met(type.met)) MET", comment: "Puce : difficulté · MET du type d'activité.")
                                        .font(AppFont.footnote)
                                        .foregroundStyle(.textSecondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                if type.id == selectedID {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.accentStrong)
                                        .accessibilityHidden(true)
                                }
                            }
                            .frame(minHeight: Metrics.minTapTarget)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(type.id == selectedID ? .isSelected : [])
                        .accessibilityIdentifier("activityType.\(type.compendiumCode)")
                    }
                } header: {
                    Text(verbatim: category.name.localized)
                }
            }
        }
        .searchable(text: $searchText, prompt: Text("Rechercher un type"))
        .navigationTitle("Type d'activité")
        .navigationBarTitleDisplayMode(.inline)
    }
}
