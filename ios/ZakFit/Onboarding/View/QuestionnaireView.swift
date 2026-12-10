import SwiftUI

// Questionnaire de démarrage (Figma 20:208, 21:199, 21:276, 22:286, 22:367, 22:431), aussi repris
// depuis les réglages pour modifier le profil, le régime ou l'objectif (décision Q5).
struct QuestionnaireView: View {
    @State private var viewModel: QuestionnaireViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var availableHeight: CGFloat = 0
    @State private var actionsHeight: CGFloat = 0
    @FocusState private var focus: QuestionnaireViewModel.Field?

    init(viewModel: QuestionnaireViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                header
                stepContent
                if let error = viewModel.error {
                    ErrorBanner(error: error)
                }
                if actionsScrollWithContent {
                    actions
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.md)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .bottom) {
            if !actionsScrollWithContent {
                actions
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.bottom, Spacing.xs)
                    .frame(maxWidth: 560)
            }
        }
        .background(.bgGrouped)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { availableHeight = $0 }
        .task { await viewModel.load() }
        .animation(.default, value: viewModel.step)
    }

    private var actionsScrollWithContent: Bool {
        ActionBarPlacement.scrollsWithContent(
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            availableHeight: availableHeight,
            actionsHeight: actionsHeight
        )
    }

    // MARK: En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            HStack(spacing: Spacing.sm) {
                if !viewModel.isFirstStep || (viewModel.step == .goal && viewModel.showsManualGoal && viewModel.consentActive) {
                    GlassIconButton("Retour", systemImage: "chevron.left") { Task { await viewModel.goBack() } }
                        .accessibilityIdentifier("questionnaire.back")
                }
                if viewModel.mode == .onboarding {
                    QuestionnaireStepBar(current: viewModel.step.rawValue, total: 6)
                } else {
                    Spacer()
                }
                if viewModel.showsLater {
                    Button("Plus tard") { viewModel.later() }
                        .buttonStyle(.textAction)
                        .disabled(viewModel.isSubmitting)
                        .accessibilityIdentifier("questionnaire.later")
                } else if viewModel.mode != .onboarding {
                    Button("Annuler") { Task { await viewModel.cancel() } }
                        .buttonStyle(.textAction)
                        .disabled(viewModel.isSubmitting)
                        .accessibilityIdentifier("questionnaire.cancel")
                }
            }
            Text(title)
                .font(AppFont.title1)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("questionnaire.\(viewModel.step.rawValue)")
        }
    }

    private var title: LocalizedStringResource {
        switch viewModel.step {
        case .profile: LocalizedStringResource("Parle-nous de toi", comment: "Titre du questionnaire, étape Profil (20:208).")
        case .activity: LocalizedStringResource("Ton rythme de vie", comment: "Titre du questionnaire, étape Activité (21:199).")
        case .diet: LocalizedStringResource("Ce que tu manges", comment: "Titre du questionnaire, étape Régime (21:276).")
        case .goal:
            viewModel.showsManualGoal
                ? LocalizedStringResource("Fixe ton objectif", comment: "Titre du questionnaire, objectif saisi (22:367).")
                : LocalizedStringResource("Ton objectif du jour", comment: "Titre du questionnaire, objectif calculé (22:286).")
        case .permissions: LocalizedStringResource("Dernière étape", comment: "Titre du questionnaire, étape Permissions (22:431).")
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch viewModel.step {
        case .profile: ProfileStep(viewModel: viewModel, focus: $focus)
        case .activity: ActivityStep(viewModel: viewModel)
        case .diet: DietStep(viewModel: viewModel)
        case .goal:
            if viewModel.showsManualGoal {
                ManualGoalStep(viewModel: viewModel, focus: $focus)
            } else {
                ComputedGoalStep(viewModel: viewModel)
            }
        case .permissions: PermissionsStep(viewModel: viewModel)
        }
    }

    // MARK: Boutons

    private var actions: some View {
        VStack(spacing: Spacing.xs) {
            Button {
                focus = nil
                Task { await viewModel.submit() }
            } label: {
                if viewModel.isSubmitting {
                    ProgressView()
                } else {
                    Text(primaryTitle)
                }
            }
            .buttonStyle(.primaryAction)
            .disabled(!viewModel.canContinue)
            .accessibilityIdentifier("questionnaire.continue")

            if viewModel.step == .goal, !viewModel.showsManualGoal {
                Button("Fixer mon objectif moi-même") { viewModel.chooseManualGoal() }
                    .buttonStyle(.textAction)
                    .disabled(viewModel.isSubmitting)
                    .accessibilityIdentifier("questionnaire.manualGoal")
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionsHeight = $0 }
    }

    private var primaryTitle: LocalizedStringResource {
        switch viewModel.step {
        case .goal where !viewModel.showsManualGoal:
            LocalizedStringResource("Valider cet objectif", comment: "Bouton de l'objectif calculé (22:286).")
        case .permissions:
            LocalizedStringResource("C'est parti", comment: "Dernier bouton du questionnaire (22:431).")
        default:
            viewModel.isLastStep
                ? LocalizedStringResource("Enregistrer", comment: "Bouton d'un écran du questionnaire repris dans les réglages.")
                : LocalizedStringResource("Continuer", comment: "Bouton d'une étape du questionnaire.")
        }
    }
}

// Barre de 6 étapes (20:140), la même que celle du consentement.
struct QuestionnaireStepBar: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...total, id: \.self) { step in
                Capsule()
                    .fill(step <= current ? Color.accentDefault : Color.fillSecondary)
                    .frame(height: 4)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel(Text("Étape \(current) sur \(total)", comment: "Barre d'étapes du questionnaire de démarrage."))
    }
}

// MARK: - 20:208 Profil

private struct ProfileStep: View {
    @Bindable var viewModel: QuestionnaireViewModel
    var focus: FocusState<QuestionnaireViewModel.Field?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.betweenFields) {
            if viewModel.isLoadingProfile {
                ProgressView().frame(maxWidth: .infinity)
            }
            LabeledField(
                "Année de naissance",
                text: $viewModel.birthYearText,
                prompt: LocalizedStringResource("1994", comment: "Exemple d'année de naissance."),
                errorMessage: viewModel.fieldErrors[.birthYear],
                focus: focus,
                equals: .birthYear
            )
            .keyboardType(.numberPad)
            .accessibilityIdentifier("questionnaire.birthYear")

            VStack(alignment: .leading, spacing: Spacing.labelToField) {
                Text("Sexe")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                Picker("Sexe", selection: $viewModel.sex) {
                    ForEach(Sex.allCases) { sex in
                        Text(sex.title).tag(Optional(sex))
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("questionnaire.sex")
                Text("La formule de Mifflin-St Jeor en a besoin pour estimer ta dépense de repos. Il ne sert qu'au calcul.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LabeledField(
                "Taille (cm)",
                text: $viewModel.heightText,
                prompt: LocalizedStringResource("180", comment: "Exemple de taille en centimètres."),
                errorMessage: viewModel.fieldErrors[.height],
                focus: focus,
                equals: .height
            )
            .keyboardType(.numberPad)
            .accessibilityIdentifier("questionnaire.height")

            if viewModel.asksWeight {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    LabeledField(
                        "Poids (kg)",
                        text: $viewModel.weightText,
                        prompt: LocalizedStringResource("86,4", comment: "Exemple de poids en kilogrammes."),
                        errorMessage: viewModel.fieldErrors[.weight],
                        focus: focus,
                        equals: .weight
                    )
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier("questionnaire.weight")
                    Text("Il devient ta première pesée.")
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                }
            }
        }
    }
}

// MARK: - 21:199 Activité

private struct ActivityStep: View {
    @Bindable var viewModel: QuestionnaireViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Niveau d'activité")
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                ForEach(ActivityLevel.allCases) { level in
                    ChoiceRow(
                        title: Text(level.title),
                        detail: Text(level.detail),
                        isSelected: viewModel.activityLevel == level
                    ) {
                        viewModel.activityLevel = level
                    }
                    .accessibilityIdentifier("questionnaire.level.\(level.rawValue)")
                }
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Ton objectif")
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                Picker("Ton objectif", selection: $viewModel.orientation) {
                    ForEach(GoalOrientation.allCases) { orientation in
                        Text(orientation.title).tag(Optional(orientation))
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("questionnaire.orientation")
            }
        }
    }
}

// Carte de choix : titre, aide, coche quand elle est choisie.
struct ChoiceRow: View {
    let title: Text
    let detail: Text?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Spacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .font(AppFont.headline)
                        .foregroundStyle(.textPrimary)
                    if let detail {
                        detail
                            .font(AppFont.subheadline)
                            .foregroundStyle(.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentDefault : Color.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(Spacing.md)
            .frame(minHeight: Metrics.minTapTarget)
            .background(.bgSurface, in: .rect(cornerRadius: Radius.field, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentDefault : Color.borderSeparator, lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 21:276 Régime et allergènes

private struct DietStep: View {
    @Bindable var viewModel: QuestionnaireViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Viande")
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                ChipFlow {
                    ForEach(MeatPreference.allCases) { preference in
                        FilterPill(Text(preference.title), isSelected: viewModel.meatPreference == preference) {
                            viewModel.meatPreference = preference
                        }
                        .disabled(viewModel.isVegetarian)
                        .accessibilityIdentifier("questionnaire.meat.\(preference.rawValue)")
                    }
                }
                Toggle("Végétarien", isOn: $viewModel.isVegetarian)
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("questionnaire.vegetarian")
                Toggle("Végan", isOn: $viewModel.isVegan)
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("questionnaire.vegan")
            }
            .card()

            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Allergènes à éviter")
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                if viewModel.allergens.isEmpty {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    ChipFlow {
                        ForEach(viewModel.allergens) { allergen in
                            FilterPill(
                                Text(verbatim: AllergenLabel.text(code: allergen.code, name: allergen.name)),
                                isSelected: viewModel.selectedAllergenIDs.contains(allergen.id)
                            ) {
                                viewModel.toggleAllergen(allergen.id)
                            }
                            .accessibilityIdentifier("questionnaire.allergen.\(allergen.code)")
                        }
                    }
                }
            }
            .card()
        }
    }
}

// MARK: - 22:286 Objectif calculé

private struct ComputedGoalStep: View {
    let viewModel: QuestionnaireViewModel

    var body: some View {
        switch viewModel.computedGoal {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 200)
        case .failed(let error):
            VStack(spacing: Spacing.md) {
                ErrorBanner(error: error)
                Button("Réessayer") { Task { await viewModel.retryComputedGoal() } }
                    .buttonStyle(.secondaryAction)
            }
        case .loaded(let goal):
            VStack(alignment: .leading, spacing: Spacing.md) {
                ComputationCard(goal: goal)
                MacroCard(goal: goal)
                Text("C'est une estimation, pas une prescription. Tu peux la changer à tout moment dans Objectifs.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// Cible et détail du calcul (REE, PAL, orientation, arrondi).
struct ComputationCard: View {
    let goal: CalorieGoal

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                Text(KcalFormat.text(goal.effectiveKcal))
                    .numberFont(.hero)
                    .foregroundStyle(.textPrimary)
                    .accessibilityIdentifier("goal.effectiveKcal")
                Text("kcal par jour")
                    .font(AppFont.subheadline)
                    .foregroundStyle(.textSecondary)
            }
            if let computation = goal.computation {
                Divider()
                ComputationLine(
                    label: Text("Dépense de repos (Mifflin-St Jeor)"),
                    value: Text("\(KcalFormat.text(computation.restingKcal)) kcal", comment: "Valeur en kcal d'une ligne du calcul.")
                )
                .accessibilityIdentifier("goal.restingKcal")
                ComputationLine(
                    label: Text("× niveau d'activité (\(computation.pal.formatted(.number.precision(.fractionLength(1)))))", comment: "Ligne du calcul : PAL."),
                    value: Text("\(KcalFormat.text(computation.totalKcal)) kcal", comment: "Valeur en kcal d'une ligne du calcul.")
                )
                ComputationLine(
                    label: Text("Orientation"),
                    value: Text(KcalFormat.signed(computation.orientationAdjustmentKcal))
                )
                ComputationLine(
                    label: Text("Arrondi à la dizaine supérieure"),
                    value: Text("\(KcalFormat.text(goal.effectiveKcal)) kcal", comment: "Valeur en kcal d'une ligne du calcul."),
                    isEmphasized: true
                )
            }
        }
        .card()
    }
}

private struct ComputationLine: View {
    let label: Text
    let value: Text
    var isEmphasized = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                label.foregroundStyle(.textSecondary)
                Spacer(minLength: Spacing.xs)
                value.foregroundStyle(.textPrimary).fontWeight(isEmphasized ? .bold : .regular)
            }
            VStack(alignment: .leading, spacing: 2) {
                label.foregroundStyle(.textSecondary)
                value.foregroundStyle(.textPrimary).fontWeight(isEmphasized ? .bold : .regular)
            }
        }
        .font(AppFont.subheadline)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

// Répartition des macros (repères ANSES), en grammes et en part de l'énergie.
struct MacroCard: View {
    let goal: CalorieGoal

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Répartition proposée (repères ANSES)")
                .font(AppFont.subheadlineEmphasized)
                .foregroundStyle(.textPrimary)
            MacroLine(color: .macroProtein, name: Text("Protéines"), percent: goal.percent(ofGrams: goal.proteinG, kcalPerGram: 4), grams: goal.proteinG)
            MacroLine(color: .macroCarbs, name: Text("Glucides"), percent: goal.percent(ofGrams: goal.carbsG, kcalPerGram: 4), grams: goal.carbsG)
            MacroLine(color: .macroFat, name: Text("Lipides"), percent: goal.percent(ofGrams: goal.fatG, kcalPerGram: 9), grams: goal.fatG)
        }
        .card()
    }
}

private struct MacroLine: View {
    let color: Color
    let name: Text
    let percent: Int
    let grams: Int

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            name.foregroundStyle(.textPrimary)
            Spacer(minLength: Spacing.xs)
            Text("\(percent) %", comment: "Part de l'énergie d'une macro.")
                .font(AppFont.caption)
                .foregroundStyle(.textSecondary)
            Text("\(grams) g", comment: "Grammes d'une macro.")
                .fontWeight(.bold)
                .foregroundStyle(.textPrimary)
        }
        .font(AppFont.subheadline)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 22:367 Objectif saisi

private struct ManualGoalStep: View {
    @Bindable var viewModel: QuestionnaireViewModel
    var focus: FocusState<QuestionnaireViewModel.Field?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            LabeledField(
                "Objectif (kcal par jour)",
                text: $viewModel.manualKcalText,
                prompt: LocalizedStringResource("2000", comment: "Exemple d'objectif calorique saisi."),
                errorMessage: viewModel.fieldErrors[.manualKcal],
                focus: focus,
                equals: .manualKcal
            )
            .keyboardType(.numberPad)
            .accessibilityIdentifier("questionnaire.manualKcal")
            Text("De 1 200 à 6 000 kcal. Les macros suivent les repères de l'ANSES.")
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if !viewModel.consentActive {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sans données de santé")
                            .font(AppFont.subheadlineEmphasized)
                            .foregroundStyle(.textPrimary)
                        Text("Sans ton accord, ZakFit ne calcule pas ton objectif et n'estime pas les calories de tes séances.")
                            .font(AppFont.footnote)
                            .foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } icon: {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(.accentStrong)
                }
                .card()
            }
        }
    }
}

// MARK: - 22:431 Permissions

private struct PermissionsStep: View {
    let viewModel: QuestionnaireViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            if viewModel.consentActive {
                PermissionCard(
                    pictogram: .health,
                    title: Text("App Santé"),
                    text: Text("Importe tes séances et tes pesées, et écris dans Santé celles que tu notes ici."),
                    buttonTitle: viewModel.healthAccessRequested ? Text("Demande envoyée") : Text("Autoriser l'accès à Santé"),
                    isDone: viewModel.healthAccessRequested
                ) {
                    Task { await viewModel.requestHealthAccess() }
                }
                .accessibilityIdentifier("questionnaire.health")
            }
            PermissionCard(
                pictogram: .reminder,
                title: Text("Rappels"),
                text: Text("Un rappel par jour à 18 h, que tu règles dans Objectifs."),
                buttonTitle: notificationTitle,
                isDone: viewModel.notificationsGranted != nil
            ) {
                Task { await viewModel.requestNotifications() }
            }
            .accessibilityIdentifier("questionnaire.notifications")
        }
    }

    private var notificationTitle: Text {
        switch viewModel.notificationsGranted {
        case true?: Text("Notifications autorisées")
        case false?: Text("Notifications refusées")
        case nil: Text("Autoriser les notifications")
        }
    }
}

private struct PermissionCard: View {
    let pictogram: Pictogram
    let title: Text
    let text: Text
    let buttonTitle: Text
    let isDone: Bool
    let action: () -> Void
    @ScaledMetric(relativeTo: .headline) private var pictogramSize: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.sm) {
                PictogramView(pictogram, size: pictogramSize)
                title
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
            }
            text
                .font(AppFont.subheadline)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: action) { buttonTitle }
                .buttonStyle(.secondaryAction)
                .disabled(isDone)
        }
        .card()
    }
}

// Calories entières au format de la langue (« 2 440 »), et ajustement signé (« − 500 kcal »).
enum KcalFormat {
    static func text(_ value: Int) -> String {
        value.formatted(.number)
    }

    static func signed(_ value: Int) -> String {
        let magnitude = abs(value).formatted(.number)
        if value < 0 { return "− \(magnitude) kcal" }
        if value > 0 { return "+ \(magnitude) kcal" }
        return "0 kcal"
    }
}

// Questionnaire qui suit le consentement accordé (lot Profil), montré par ZakFitApp tant que
// SessionStore.isQuestionnairePending est vrai.
struct OnboardingQuestionnaireScreen: View {
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.healthProfileService) private var healthProfileService
    @Environment(\.calorieGoalService) private var calorieGoalService
    @Environment(\.foodService) private var foodService
    @Environment(\.weighInService) private var weighInService
    @Environment(\.reminderSettingsService) private var reminderSettingsService
    @Environment(\.notifications) private var notifications
    @Environment(\.healthKit) private var healthKit

    var body: some View {
        QuestionnaireView(viewModel: makeViewModel())
    }

    private func makeViewModel() -> QuestionnaireViewModel {
        let session = sessionStore
        return QuestionnaireViewModel(
            mode: .onboarding,
            session: session,
            healthProfileService: healthProfileService,
            calorieGoalService: calorieGoalService,
            foodService: foodService,
            weighInService: weighInService,
            reminderService: reminderSettingsService,
            notifications: notifications,
            healthKit: healthKit,
            consentActive: session.user?.healthConsentActive ?? false
        ) { goal in
            if goal != nil, let current = session.user {
                session.updateProfile(current.replacing(calorieGoalDefined: true))
            }
            session.finishQuestionnaire()
        }
    }
}

#if DEBUG
#Preview("Questionnaire, light") {
    OnboardingQuestionnaireScreen()
        .environment(SessionStore.preview())
}
#endif
