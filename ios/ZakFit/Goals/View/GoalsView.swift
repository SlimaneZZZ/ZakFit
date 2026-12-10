import SwiftUI

// Onglet Objectifs (Figma 28:696, sombre 32:532) : objectif calorique, objectifs d'activité, poids, réglages,
// déconnexion (identifiant goals.logOut), suppression du compte et mention médicale (RG50).
// Pendant la visite sans compte, les réglages liés au compte sont masqués : « Quitter la visite » les remplace.
struct GoalsView: View {
    @State private var viewModel: GoalsViewModel
    @State private var path: [GoalsDestination] = []
    @State private var questionnaire: QuestionnaireViewModel?
    @State private var activityGoalEditor: ActivityGoalEditorViewModel?
    @State private var pendingGoalDeletion: ActivityGoal?
    @Environment(\.locale) private var locale
    // Visite sans compte : chaque écriture ouvre l'alerte « Créer un compte ».
    @Environment(SessionStore.self) private var sessionStore

    init(viewModel: GoalsViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    private var session: SessionStore { viewModel.session }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    WideScreenTitle("Objectifs")
                    content
                    footer
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.bottom, Spacing.lg)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(.bgGrouped)
            .navigationTitle("Objectifs")
            .wideScreenTitleBar()
            .task { await viewModel.load() }
            .refreshable { await viewModel.load() }
            .navigationDestination(for: GoalsDestination.self) { destination in
                destinationView(destination)
            }
            .fullScreenCover(item: $questionnaire) { questionnaire in
                QuestionnaireView(viewModel: questionnaire)
            }
            // Feuille fermée : la page relit ses objectifs (enregistrés ou non, la lecture est la même).
            .sheet(item: $activityGoalEditor, onDismiss: { Task { await viewModel.load() } }) { editor in
                ActivityGoalEditorView(viewModel: editor)
            }
            .alert(
                Text("Supprimer cet objectif ?"),
                isPresented: Binding(get: { pendingGoalDeletion != nil }, set: { if !$0 { pendingGoalDeletion = nil } }),
                presenting: pendingGoalDeletion
            ) { goal in
                Button("Annuler", role: .cancel) {}
                Button("Supprimer", role: .destructive) { Task { await viewModel.delete(goal) } }
                    .accessibilityIdentifier("goals.confirmDeleteActivityGoal")
            } message: { _ in
                Text("Sa progression passée reste dans ton historique.")
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
                .accessibilityIdentifier("goals.loading")
        case .failed(let error):
            VStack(spacing: Spacing.md) {
                ErrorBanner(error: error)
                Button("Réessayer") { Task { await viewModel.load() } }
                    .buttonStyle(.secondaryAction)
                    .accessibilityIdentifier("goals.retry")
            }
        case .loaded(let overview):
            if let error = viewModel.actionError {
                ErrorBanner(error: error)
            }
            CalorieGoalCard(goal: overview.calorieGoal) {
                if sessionStore.canWrite() { openGoalEditor(hasGoal: overview.calorieGoal != nil) }
            }
            activitySection(overview)
            weightSection(overview)
            if !sessionStore.isGuest {
                settingsSection
            }
        }
    }

    // MARK: Sections

    private func activitySection(_ overview: GoalsOverview) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            SectionTitle(text: Text("Objectifs d'activité"))
            VStack(spacing: 0) {
                ForEach(viewModel.currentActivityGoals) { goal in
                    ActivityGoalRow(
                        goal: goal,
                        categoryName: viewModel.categoryName(for: goal),
                        progress: overview.progress[goal.id]
                    )
                    .contextMenu {
                        Button("Modifier la valeur", systemImage: "pencil") {
                            if sessionStore.canWrite() { activityGoalEditor = viewModel.makeActivityGoalEditor(editing: goal) }
                        }
                        Button("Supprimer", systemImage: "trash", role: .destructive) {
                            if sessionStore.canWrite() {
                                viewModel.clearActionError()
                                pendingGoalDeletion = goal
                            }
                        }
                    }
                    .accessibilityAction(named: Text("Modifier la valeur")) {
                        if sessionStore.canWrite() { activityGoalEditor = viewModel.makeActivityGoalEditor(editing: goal) }
                    }
                    .accessibilityAction(named: Text("Supprimer")) {
                        if sessionStore.canWrite() { pendingGoalDeletion = goal }
                    }
                    Divider().padding(.leading, Spacing.md)
                }
                Button {
                    if sessionStore.canWrite() { activityGoalEditor = viewModel.makeActivityGoalEditor() }
                } label: {
                    SettingsRowLabel(systemImage: "plus", title: Text("Ajouter un objectif d'activité"), tinted: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goals.addActivityGoal")
            }
            .card(padding: 0)
        }
    }

    private func weightSection(_ overview: GoalsOverview) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            SectionTitle(text: Text("Poids"))
            VStack(spacing: 0) {
                NavigationLink(value: GoalsDestination.weight) {
                    SettingsRowLabel(
                        pictogram: .scale,
                        title: Text("Dernière pesée"),
                        value: overview.latestWeighIn.map { Text("\(WeightInput.text($0.weightKg)) kg", comment: "Poids d'une pesée.") }
                            ?? (viewModel.consentActive ? Text(verbatim: "–") : Text("Accord santé requis")),
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goals.weight")
                if viewModel.consentActive {
                    Divider().padding(.leading, Spacing.md)
                    // Un bouton plutôt qu'un lien : la règle des écritures passe avant d'ouvrir l'écran Poids.
                    Button {
                        if sessionStore.canWrite() { path.append(.weight) }
                    } label: {
                        SettingsRowLabel(systemImage: "plus", title: Text("Ajouter la pesée du jour"), tinted: true, showsChevron: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("goals.addWeighIn")
                }
            }
            .card(padding: 0)
        }
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            SectionTitle(text: Text("Réglages"))
            VStack(spacing: 0) {
                Button {
                    openQuestionnaire(.editProfile)
                } label: {
                    SettingsRowLabel(pictogram: .profile, title: Text("Profil"), value: viewModel.profile.map { Text(verbatim: $0.firstName) }, showsChevron: true)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.consentActive)
                .accessibilityIdentifier("goals.profile")
                Divider().padding(.leading, Spacing.md)
                Button {
                    openQuestionnaire(.editDiet)
                } label: {
                    SettingsRowLabel(pictogram: .diet, title: Text("Régimes et allergènes"), showsChevron: true)
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.consentActive)
                .accessibilityIdentifier("goals.diet")
                Divider().padding(.leading, Spacing.md)
                NavigationLink(value: GoalsDestination.reminders) {
                    SettingsRowLabel(
                        pictogram: .reminder,
                        title: Text("Rappels"),
                        value: viewModel.reminderSummary.map { Text(verbatim: ReminderFormat.short($0, locale: locale)) } ?? Text("Coupés"),
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goals.reminders")
                Divider().padding(.leading, Spacing.md)
                NavigationLink(value: GoalsDestination.healthApp) {
                    SettingsRowLabel(
                        pictogram: .health,
                        title: Text("App Santé"),
                        value: viewModel.consentActive && !sessionStore.isGuest && viewModel.healthKit.isAvailable ? Text("Connectée") : Text("Non connectée"),
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goals.healthApp")
            }
            .card(padding: 0)
            if !viewModel.consentActive {
                Text("Le profil, le régime et les pesées demandent ton accord santé.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 0) {
                NavigationLink(value: GoalsDestination.healthData) {
                    SettingsRowLabel(
                        pictogram: .consent,
                        title: Text("Données de santé"),
                        value: viewModel.consentActive ? Text("Accordé") : Text("Non accordé"),
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goals.healthData")
                Divider().padding(.leading, Spacing.md)
                NavigationLink(value: GoalsDestination.account) {
                    SettingsRowLabel(pictogram: .account, title: Text("Compte et mot de passe"), showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goals.account")
            }
            .card(padding: 0)
            .padding(.top, Spacing.xs)
        }
    }

    // Déconnexion, suppression et mention médicale : visibles même si le chargement a échoué.
    // Pendant la visite : « Quitter la visite » à la place de la déconnexion et de la suppression.
    private var footer: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            if sessionStore.isGuest {
                VStack(spacing: 0) {
                    Button {
                        sessionStore.leaveGuestTour()
                    } label: {
                        Text("Quitter la visite", comment: "Objectifs, pendant la visite sans compte : retour à l'accueil, à la place de la déconnexion.")
                    }
                    .buttonStyle(.textAction)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.xxs)
                    .accessibilityIdentifier("goals.leaveTour")
                }
                .card(padding: Spacing.xxs)
            } else {
                accountActions
            }

            MedicalNotice()
        }
    }

    private var accountActions: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            VStack(spacing: 0) {
                Button("Se déconnecter") { viewModel.logOut() }
                    .buttonStyle(.textAction)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.xxs)
                    .accessibilityIdentifier("goals.logOut")
                Divider()
                NavigationLink(value: GoalsDestination.deleteAccount) {
                    Text("Supprimer mon compte")
                        .font(AppFont.headline)
                        .foregroundStyle(.statusDangerText)
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                        .padding(.vertical, Spacing.xxs)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("goals.deleteAccount")
            }
            .card(padding: Spacing.xxs)

            if let error = session.logOutError {
                ErrorBanner(error: error)
            }
        }
    }

    // MARK: Navigation

    @ViewBuilder
    private func destinationView(_ destination: GoalsDestination) -> some View {
        switch destination {
        case .weight:
            WeightView(viewModel: viewModel.makeWeight())
        case .reminders:
            RemindersView(viewModel: viewModel.makeReminders())
        case .healthApp:
            HealthSettingsScreen()
        case .healthData:
            HealthDataView(viewModel: viewModel.makeConsent())
        case .account:
            AccountFormView(viewModel: viewModel.makeAccount())
        case .deleteAccount:
            DeleteAccountView(viewModel: viewModel.makeAccount())
        }
    }

    // Sans objectif : le questionnaire complet avec l'accord, sinon la saisie (22:367).
    private func openGoalEditor(hasGoal: Bool) {
        if !hasGoal && viewModel.consentActive {
            openQuestionnaire(.onboarding)
        } else {
            openQuestionnaire(.editGoal)
        }
    }

    private func openQuestionnaire(_ mode: QuestionnaireMode) {
        questionnaire = viewModel.makeQuestionnaire(mode: mode) { goal in
            if let goal { viewModel.calorieGoalSaved(goal) }
            questionnaire = nil
            Task { await viewModel.load() }
        }
    }
}

enum GoalsDestination: Hashable {
    case weight
    case reminders
    case healthApp
    case healthData
    case account
    case deleteAccount
}

extension QuestionnaireViewModel: Identifiable {
    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}

// MARK: - Cartes et lignes

private struct SectionTitle: View {
    let text: Text

    var body: some View {
        text
            .font(AppFont.headline)
            .foregroundStyle(.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

// Carte de l'objectif calorique : puce Calculé ou Saisi, kcal par jour, macros, « Modifier l'objectif ».
private struct CalorieGoalCard: View {
    let goal: CalorieGoal?
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text("Objectif calorique")
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                Spacer()
                if let goal {
                    Text(goal.mode.title)
                        .font(AppFont.captionEmphasized)
                        .foregroundStyle(goal.mode == .computed ? Color.statusSuccessText : Color.textSecondary)
                        .padding(.horizontal, Spacing.xs)
                        .padding(.vertical, 3)
                        .background(goal.mode == .computed ? Color.statusSuccessSoft : Color.fillSecondary, in: .capsule)
                        .accessibilityIdentifier("goals.calorieMode")
                }
            }
            if let goal {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                    Text(KcalFormat.text(goal.effectiveKcal))
                        .numberFont(.large)
                        .foregroundStyle(.textPrimary)
                        .accessibilityIdentifier("goals.calorieKcal")
                    Text("kcal par jour")
                        .font(AppFont.subheadline)
                        .foregroundStyle(.textSecondary)
                }
                Text("Protéines \(goal.proteinG) g · Glucides \(goal.carbsG) g · Lipides \(goal.fatG) g", comment: "Macros de l'objectif calorique, en grammes.")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(goal.warnings, id: \.self) { warning in
                    Label { Text(warning.message) } icon: { Image(systemName: "exclamationmark.triangle") }
                        .font(AppFont.footnote)
                        .foregroundStyle(.statusWarningText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button("Modifier l'objectif", action: edit)
                    .buttonStyle(.secondaryAction)
                    .accessibilityIdentifier("goals.editCalorieGoal")
            } else {
                Text("Tu n'as pas encore d'objectif. Termine ton profil ou fixe-le toi-même.")
                    .font(AppFont.subheadline)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Définir mon objectif", action: edit)
                    .buttonStyle(.primaryAction)
                    .accessibilityIdentifier("goals.defineCalorieGoal")
            }
        }
        .card()
    }
}

private struct ActivityGoalRow: View {
    let goal: ActivityGoal
    let categoryName: String?
    let progress: ActivityGoalProgress?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(ActivityGoalFormat.title(goal, categoryName: categoryName))
                    .font(AppFont.body)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Spacing.xs)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    if let progress {
                        Text(verbatim: progress.achieved.rounded(scale: 0).formatted())
                            .font(AppFont.headline)
                    }
                    Text(verbatim: "/ \(goal.targetValue.formatted())")
                        .font(AppFont.caption)
                        .foregroundStyle(.textSecondary)
                }
                .monospacedDigit()
                .foregroundStyle(.textPrimary)
            }
            ProgressView(value: min(Double(truncating: (progress?.percent ?? 0) as NSDecimalNumber), 100), total: 100)
                .tint(.accentDefault)
        }
        .padding(Spacing.md)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("goals.activityGoal")
    }
}

// Ligne de réglage : pictogramme maison (ou, pour une commande comme « Ajouter », icône orange sur tuile douce),
// titre, valeur, chevron. 44 pt au moins.
struct SettingsRowLabel: View {
    private enum Icon {
        case pictogram(Pictogram)
        case symbol(String)
    }

    private let icon: Icon
    let title: Text
    var value: Text?
    var tinted = false
    var showsChevron = false
    @ScaledMetric(relativeTo: .body) private var tileSize: CGFloat = 30

    // Ligne illustrée par un pictogramme (réglages, pesée).
    init(pictogram: Pictogram, title: Text, value: Text? = nil, tinted: Bool = false, showsChevron: Bool = false) {
        self.icon = .pictogram(pictogram)
        self.title = title
        self.value = value
        self.tinted = tinted
        self.showsChevron = showsChevron
    }

    // Ligne de commande (« Ajouter… ») : le SF Symbol garde sa tuile orange.
    init(systemImage: String, title: Text, value: Text? = nil, tinted: Bool = false, showsChevron: Bool = false) {
        self.icon = .symbol(systemImage)
        self.title = title
        self.value = value
        self.tinted = tinted
        self.showsChevron = showsChevron
    }

    var body: some View {
        HStack(spacing: Spacing.sm) {
            iconView
            ViewThatFits(in: .horizontal) {
                HStack {
                    titleText
                    Spacer(minLength: Spacing.xs)
                    valueText
                }
                VStack(alignment: .leading, spacing: 2) {
                    titleText
                    valueText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .font(AppFont.body)
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.xs)
        .frame(minHeight: Metrics.minTapTarget + 8)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .pictogram(let pictogram):
            PictogramView(pictogram, size: tileSize)
        case .symbol(let systemImage):
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.accentStrong)
                .frame(width: tileSize, height: tileSize)
                .background(.accentSoft, in: .rect(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    private var titleText: some View {
        title
            .foregroundStyle(tinted ? Color.textTint : Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var valueText: some View {
        if let value {
            value.foregroundStyle(.textSecondary)
        }
    }
}

enum ActivityGoalFormat {
    // « Minutes actives par semaine », « Kcal brûlées par séance · Cardio ».
    static func title(_ goal: ActivityGoal, categoryName: String?) -> String {
        let base: String = switch (goal.metric, goal.period) {
        case (.minutes, .day): String(localized: "Minutes actives par jour", comment: "Objectif d'activité : minutes par jour.")
        case (.minutes, _): String(localized: "Minutes actives par semaine", comment: "Objectif d'activité : minutes par semaine.")
        case (.sessions, .day): String(localized: "Séances par jour", comment: "Objectif d'activité : séances par jour.")
        case (.sessions, _): String(localized: "Séances par semaine", comment: "Objectif d'activité : séances par semaine.")
        case (.kcal, .day): String(localized: "Kcal brûlées par jour", comment: "Objectif d'activité : kcal par jour.")
        case (.kcal, .week): String(localized: "Kcal brûlées par semaine", comment: "Objectif d'activité : kcal par semaine.")
        case (.kcal, .session): String(localized: "Kcal brûlées par séance", comment: "Objectif d'activité : kcal par séance.")
        }
        guard let categoryName else { return base }
        return "\(base) · \(categoryName)"
    }
}

enum ReminderFormat {
    // « 18:00 » en français, « 6:00 PM » en anglais : le format horaire de la langue et du réglage 12/24 h,
    // comme l'aperçu de l'écran Rappels (relecture R2, m3).
    static func short(_ time: ReminderTime, locale: Locale) -> String {
        RemindersViewModel.displayText(time, locale: locale)
    }
}

#if DEBUG
#Preview("Goals, light") {
    let session = SessionStore.preview()
    GoalsView(viewModel: GoalsViewModel(
        session: session,
        calorieGoalService: CalorieGoalService(apiClient: .preview),
        activityGoalService: ActivityGoalService(apiClient: .preview),
        weighInService: WeighInService(apiClient: .preview),
        reminderSettingsService: ReminderSettingsService(apiClient: .preview),
        healthProfileService: HealthProfileService(apiClient: .preview),
        healthConsentService: HealthConsentService(apiClient: .preview),
        profileService: ProfileService(apiClient: .preview, keychain: .preview),
        foodService: FoodService(apiClient: .preview),
        healthKit: HealthKitService(),
        notifications: LocalNotificationScheduler()
    ))
    .environment(session)
}

#Preview("Goals, dark") {
    let session = SessionStore.preview()
    GoalsView(viewModel: GoalsViewModel(
        session: session,
        calorieGoalService: CalorieGoalService(apiClient: .preview),
        activityGoalService: ActivityGoalService(apiClient: .preview),
        weighInService: WeighInService(apiClient: .preview),
        reminderSettingsService: ReminderSettingsService(apiClient: .preview),
        healthProfileService: HealthProfileService(apiClient: .preview),
        healthConsentService: HealthConsentService(apiClient: .preview),
        profileService: ProfileService(apiClient: .preview, keychain: .preview),
        foodService: FoodService(apiClient: .preview),
        healthKit: HealthKitService(),
        notifications: LocalNotificationScheduler()
    ))
    .environment(session)
        .preferredColorScheme(.dark)
}
#endif
