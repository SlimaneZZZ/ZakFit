import SwiftUI

// Formulaire « Nouvel aliment » (Figma Custom food 26:389), poussé depuis la recherche : nom, valeurs pour 100 g avec
// le contrôle RG18 en direct, unité facultative, groupe, allergènes et étiquettes. « Créer » ouvre ensuite la fiche.
// Écarts : fibres, alcool et groupe ajoutés (facultatifs) ; étiquettes en interrupteurs sur l'écran ; allergènes
// choisis dans une feuille (non maquettée).
struct CustomFoodFormView: View {
    @State private var viewModel: CustomFoodFormViewModel
    @State private var showsAllergens = false
    @FocusState private var focus: CustomFoodField?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let onCreated: (FoodDetail) -> Void

    init(viewModel: CustomFoodFormViewModel, onCreated: @escaping (FoodDetail) -> Void) {
        self.viewModel = viewModel
        self.onCreated = onCreated
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                FoodPicture(ciqualCode: nil, size: 88)
                    .frame(maxWidth: .infinity)
                LabeledField(
                    // Clé distincte de « Nom » (nom de famille à l'inscription, « Last name » en anglais).
                    "Nom de l'aliment",
                    text: $viewModel.name,
                    prompt: LocalizedStringResource("ex. Pancakes protéinés maison", comment: "Exemple de nom d'aliment personnalisé."),
                    errorMessage: viewModel.problem(for: .name),
                    focus: $focus,
                    equals: .name
                )
                .accessibilityIdentifier("custom.name")

                valuesSection
                portionSection
                detailsSection

                Label {
                    Text("Sans allergènes renseignés, un aliment n'est jamais présenté comme compatible. Celui-ci n'est visible que par toi.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lock")
                        .foregroundStyle(.iconSecondary)
                }
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)

                if let error = viewModel.submitError {
                    Text(error)
                        .font(AppFont.footnote)
                        .foregroundStyle(.statusDangerText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("custom.submitError")
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.bgGrouped)
        .navigationTitle("Nouvel aliment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if viewModel.isSaving {
                    ProgressView()
                } else {
                    Button("Créer", systemImage: "checkmark") {
                        focus = nil
                        Task {
                            if let food = await viewModel.save() { onCreated(food) }
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.accentDefault)
                    .disabled(!viewModel.canSave)
                    .accessibilityIdentifier("custom.create")
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { focus = nil }
            }
        }
        .sheet(isPresented: $showsAllergens) {
            AllergenPicker(viewModel: viewModel)
        }
        .task { await viewModel.loadReferences() }
    }

    // « Valeurs pour 100 g » : énergie et macronutriments obligatoires, fibres et alcool facultatifs, puis le contrôle RG18.
    private var valuesSection: some View {
        @Bindable var viewModel = viewModel
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Valeurs pour 100 g")
                .font(AppFont.headline)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                NumberRow(title: Text("Énergie (kcal)"), text: $viewModel.kcalText, problem: viewModel.problem(for: .kcal), focus: $focus, field: .kcal)
                rowDivider
                NumberRow(title: Text("Protéines (g)"), text: $viewModel.proteinText, problem: viewModel.problem(for: .protein), focus: $focus, field: .protein)
                rowDivider
                NumberRow(title: Text("Glucides (g)"), text: $viewModel.carbsText, problem: viewModel.problem(for: .carbs), focus: $focus, field: .carbs)
                rowDivider
                NumberRow(title: Text("Lipides (g)"), text: $viewModel.fatText, problem: viewModel.problem(for: .fat), focus: $focus, field: .fat)
                rowDivider
                NumberRow(title: Text("Fibres (g, facultatif)"), text: $viewModel.fiberText, problem: viewModel.problem(for: .fiber), focus: $focus, field: .fiber)
                rowDivider
                NumberRow(title: Text("Alcool (g, facultatif)"), text: $viewModel.alcoholText, problem: viewModel.problem(for: .alcohol), focus: $focus, field: .alcohol)
            }
            .card(padding: 0)
            EnergyCheckText(check: viewModel.energyCheck, sumTooHigh: viewModel.macroSumTooHigh)
                .accessibilityIdentifier("custom.energyCheck")
        }
    }

    private var portionSection: some View {
        @Bindable var viewModel = viewModel
        return VStack(alignment: .leading, spacing: Spacing.betweenFields) {
            LabeledField(
                "Unité (facultatif)",
                text: $viewModel.portionLabel,
                prompt: LocalizedStringResource("ex. 1 pancake", comment: "Exemple de libellé d'unité."),
                errorMessage: viewModel.problem(for: .portionLabel),
                focus: $focus,
                equals: .portionLabel
            )
            .accessibilityIdentifier("custom.portionLabel")
            LabeledField(
                "Poids de l'unité (g)",
                text: $viewModel.portionGramsText,
                prompt: LocalizedStringResource("ex. 40", comment: "Exemple de poids d'unité, en grammes."),
                errorMessage: viewModel.problem(for: .portionGrams),
                focus: $focus,
                equals: .portionGrams
            )
            .keyboardType(.decimalPad)
            .accessibilityIdentifier("custom.portionGrams")
        }
    }

    // Groupe, allergènes et étiquettes (porc ⇒ viande ⇒ produit animal).
    private var detailsSection: some View {
        @Bindable var viewModel = viewModel
        // Aux tailles d'accessibilité, libellé et valeur s'empilent (sinon « Aucun » se coupe en syllabes).
        let rowLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Spacing.sm))
        return VStack(spacing: 0) {
            // Hors d'un Form, un Picker en menu n'affiche pas son libellé : on le pose à gauche.
            rowLayout {
                Text("Groupe (facultatif)")
                    .foregroundStyle(.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Picker(selection: $viewModel.foodGroupID) {
                    Text("Aucun").tag(UUID?.none)
                    ForEach(viewModel.groups) { group in
                        Text(verbatim: Self.capitalizingFirst(group.name.localized))
                            .tag(UUID?.some(group.id))
                    }
                } label: {
                    Text("Groupe (facultatif)")
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(.textSecondary)
            }
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? Spacing.xs : 0)
            .frame(minHeight: Metrics.fieldHeight)
            .accessibilityIdentifier("custom.group")
            rowDivider

            Button {
                focus = nil
                showsAllergens = true
            } label: {
                HStack(spacing: Spacing.sm) {
                    rowLayout {
                        Text("Allergènes")
                            .foregroundStyle(.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(verbatim: allergenSummary)
                            .foregroundStyle(.textSecondary)
                            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                    }
                    Image(systemName: "chevron.right")
                        .font(AppFont.footnote.weight(.semibold))
                        .foregroundStyle(.textTertiary)
                        .accessibilityHidden(true)
                }
                .font(AppFont.body)
                .padding(.horizontal, Spacing.md)
                .padding(.vertical, Spacing.xs)
                .frame(minHeight: Metrics.fieldHeight)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("custom.allergens")
            rowDivider

            Text("Étiquettes")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.md)
                .padding(.top, Spacing.sm)
                .accessibilityAddTraits(.isHeader)
            LabelToggle(title: Text("Contient du porc"), isOn: Binding(get: { viewModel.containsPork }, set: { viewModel.setPork($0) }))
                .accessibilityIdentifier("custom.pork")
            LabelToggle(title: Text("Contient de la viande"), isOn: Binding(get: { viewModel.containsMeat }, set: { viewModel.setMeat($0) }))
                .accessibilityIdentifier("custom.meat")
            LabelToggle(title: Text("Produit animal"), isOn: Binding(get: { viewModel.containsAnimalProduct }, set: { viewModel.setAnimalProduct($0) }))
                .accessibilityIdentifier("custom.animal")
            LabelToggle(
                title: Text("Contient de l'alcool"),
                isOn: Binding(get: { viewModel.containsAlcohol }, set: { viewModel.alcoholLabelChosen = $0 })
            )
            .disabled(viewModel.alcoholLabelRequired)
            .accessibilityIdentifier("custom.alcohol")
        }
        .padding(.bottom, Spacing.xs)
        .card(padding: 0)
    }

    // « Gluten, Œufs, Lait », ou « Aucun ».
    private var allergenSummary: String {
        let names = viewModel.selectedAllergens.map { AllergenLabel.text(code: $0.code, name: $0.name) }
        return names.isEmpty ? String(localized: "Aucun", comment: "Aucun allergène choisi.") : names.formatted(.list(type: .and, width: .narrow))
    }

    // Les groupes de CIQUAL commencent par une minuscule (« produits céréaliers »).
    private static func capitalizingFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    private var rowDivider: some View {
        Divider()
            .overlay(Color.borderSeparator)
            .padding(.leading, Spacing.md)
    }
}

// Rangée « Énergie (kcal) … 220 » de la carte des valeurs : libellé à gauche, nombre à droite (pavé décimal).
private struct NumberRow: View {
    let title: Text
    @Binding var text: String
    let problem: LocalizedStringResource?
    let focus: FocusState<CustomFoodField?>.Binding
    let field: CustomFoodField
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
                : AnyLayout(HStackLayout(spacing: Spacing.sm))
            layout {
                title
                    .foregroundStyle(.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextField(text: $text, prompt: Text(verbatim: "0").foregroundStyle(.textTertiary)) { title }
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                    .monospacedDigit()
                    .focused(focus, equals: field)
                    .frame(minWidth: 80)
                    .accessibilityHint(problem.map { Text($0) } ?? Text(verbatim: ""))
            }
            .font(AppFont.body)
            if let problem {
                Text(problem)
                    .font(AppFont.footnote)
                    .foregroundStyle(.statusDangerText)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: Metrics.fieldHeight)
        .contentShape(.rect)
        .onTapGesture { focus.wrappedValue = field }
    }
}

// Interrupteur d'une étiquette (RG21).
private struct LabelToggle: View {
    let title: Text
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            title
                .font(AppFont.body)
                .foregroundStyle(.textPrimary)
        }
        .tint(.accentDefault)
        .padding(.horizontal, Spacing.md)
        .frame(minHeight: Metrics.minTapTarget)
    }
}

// Texte du contrôle RG18 (Figma) : cohérent, ou trop loin avec l'écart toléré.
private struct EnergyCheckText: View {
    let check: EnergyCheck?
    let sumTooHigh: Bool

    var body: some View {
        Group {
            if sumTooHigh {
                Label {
                    Text("Protéines, glucides et lipides font au plus 100 g pour 100 g.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .foregroundStyle(.statusDangerText)
            } else if let check {
                let formula = Self.formula(check)
                let shown = EnergyCheckFormat.values(check)
                let computed = shown.computed
                let declared = shown.declared
                if check.isConsistent {
                    Label {
                        Text("Contrôle : \(formula) = \(computed) kcal, proche des \(declared) saisies. C'est cohérent.", comment: "Contrôle RG18 réussi : formule, énergie calculée, énergie saisie.")
                    } icon: {
                        Image(systemName: "checkmark.circle")
                    }
                    .foregroundStyle(.textSecondary)
                } else {
                    Label {
                        Text("Contrôle : \(formula) = \(computed) kcal, trop loin des \(declared) saisies (écart toléré : \(shown.tolerance) kcal). Corrige l'énergie ou les macronutriments.", comment: "Contrôle RG18 échoué : formule, énergie calculée, énergie saisie, écart toléré.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .foregroundStyle(.statusDangerText)
                }
            } else {
                Label {
                    Text("Contrôle : l'énergie doit rester proche de 4 × protéines + 4 × glucides + 9 × lipides.")
                } icon: {
                    Image(systemName: "info.circle")
                }
                .foregroundStyle(.textSecondary)
            }
        }
        .font(AppFont.footnote)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Spacing.xxs)
    }

    // « 4 × protéines + 4 × glucides + 9 × lipides », avec les fibres et l'alcool s'ils sont saisis.
    private static func formula(_ check: EnergyCheck) -> String {
        var parts = [String(localized: "4 × protéines + 4 × glucides + 9 × lipides", comment: "Formule de l'énergie (RG18).")]
        if check.includesFiber { parts.append(String(localized: "2 × fibres", comment: "Terme des fibres dans la formule de l'énergie.")) }
        if check.includesAlcohol { parts.append(String(localized: "7 × alcool", comment: "Terme de l'alcool dans la formule de l'énergie.")) }
        return parts.joined(separator: " + ")
    }
}

// Chiffres du contrôle RG18 (énergie saisie, calculée, écart toléré), tels qu'ils s'affichent : ils ne doivent jamais
// faire lire le contraire du verdict (relectures M5 et m1). Par défaut : saisie et écart à 1 décimale, calculé à 2.
// Si, sur les chiffres affichés, l'écart lu tombe du mauvais côté de la tolérance (100,04 saisies, 80 calculées,
// 20,008 tolérées → « 100 », « 80 », « 20 » : un écart de 20 qui paraît accepté), les trois chiffres gagnent une
// décimale, jusqu'à 3 pour la saisie (l'arrondi comparé) et 4 pour le calculé et l'écart (la précision du calcul) :
// à ce niveau, ce sont les valeurs exactes du contrôle, et la lecture suit forcément le verdict.
enum EnergyCheckFormat {
    struct Shown: Equatable {
        let declared: String
        let computed: String
        let tolerance: String
    }

    static func values(_ check: EnergyCheck, locale: Locale = .autoupdatingCurrent) -> Shown {
        for level in 1...4 {
            let declaredDigits = min(level, 3)
            let computedDigits = max(level, 2)
            let declared = check.declared.rounded(scale: 3).rounded(scale: declaredDigits)
            let computed = check.computed.rounded(scale: computedDigits)
            let tolerance = check.tolerance.rounded(scale: level)
            let readsConsistent = abs(declared - computed) <= tolerance
            if readsConsistent == check.isConsistent || level == 4 {
                return Shown(
                    declared: text(declared, digits: declaredDigits, locale: locale),
                    computed: text(computed, digits: computedDigits, locale: locale),
                    tolerance: text(tolerance, digits: level, locale: locale)
                )
            }
        }
        preconditionFailure("Le niveau 4 renvoie toujours.")
    }

    static func computed(_ check: EnergyCheck, locale: Locale = .autoupdatingCurrent) -> String {
        values(check, locale: locale).computed
    }

    private static func text(_ value: Decimal, digits: Int, locale: Locale) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))
    }
}

// Choix des allergènes (14 allergènes réglementaires, libellés courts du catalogue). Non maquetté dans Figma.
private struct AllergenPicker: View {
    let viewModel: CustomFoodFormViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.allergens {
                case .idle, .loading:
                    ProgressView()
                case .failed(let error):
                    VStack(spacing: Spacing.md) {
                        ErrorBanner(error: error)
                        Button("Réessayer") {
                            Task { await viewModel.loadReferences() }
                        }
                        .buttonStyle(.secondaryAction)
                    }
                    .padding(Spacing.screenMargin)
                case .loaded(let allergens):
                    List(allergens) { allergen in
                        let selected = viewModel.allergenIDs.contains(allergen.id)
                        Button {
                            viewModel.toggleAllergen(allergen.id)
                        } label: {
                            HStack {
                                Text(verbatim: AllergenLabel.text(code: allergen.code, name: allergen.name))
                                    .foregroundStyle(.textPrimary)
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.accentStrong)
                                }
                            }
                            .frame(minHeight: Metrics.minTapTarget)
                            .contentShape(.rect)
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("allergen.\(allergen.code)")
                    }
                }
            }
            .navigationTitle("Allergènes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK", systemImage: "checkmark") { dismiss() }
                        .accessibilityIdentifier("allergens.done")
                }
            }
        }
        .presentationDetents([.large])
    }
}

#if DEBUG
#Preview("Custom food, light") {
    let environment = AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample))
    NavigationStack {
        CustomFoodFormView(
            viewModel: CustomFoodFormViewModel(repository: environment.foodRepository, session: environment.session),
            onCreated: { _ in }
        )
    }
}
#endif
