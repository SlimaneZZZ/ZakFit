import SwiftUI

// Écran Activités (Figma 27:522, sombre 32:372) : carte « Cette semaine », capsules de catégorie, menus période,
// durée et tri, puis les séances groupées par jour. « Modifier » et « Supprimer » au balayage (40:1258).
// Une List, et non un ScrollView, pour les actions de balayage ; chaque ligne garde l'allure d'une carte.
struct ActivitiesView: View {
    @State private var viewModel: ActivitiesViewModel
    @State private var editor: ActivityEditorViewModel?
    // Séance dont la suppression attend la confirmation.
    @State private var pendingDeletion: Activity?
    // Visite sans compte : chaque écriture ouvre l'invitation à créer un compte.
    @Environment(\.writeAccess) private var writeAccess

    init(viewModel: ActivitiesViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    WideScreenTitle("Activités")
                    WeekSummaryCard(summary: viewModel.weekSummary)
                    CategoryPills(viewModel: viewModel)
                    FilterMenus(viewModel: viewModel)
                    messages
                }
                .plainCardRow()

                content
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(.bgGrouped)
            .environment(\.defaultMinListRowHeight, 0)
            .navigationTitle("Activités")
            .wideScreenTitleBar()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        writeAccess.perform { editor = viewModel.makeEditor() }
                    } label: {
                        Label("Nouvelle séance", systemImage: "plus")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.accentDefault)
                    .accessibilityIdentifier("activities.add")
                }
            }
            .refreshingTask(id: viewModel.filters) {
                await viewModel.load()
            }
            .refreshable {
                await viewModel.load()
            }
            .sheet(item: $editor) { editor in
                ActivityEditorView(viewModel: editor)
            }
            .alert(
                Text("Supprimer cette séance ?"),
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                presenting: pendingDeletion
            ) { activity in
                Button("Annuler", role: .cancel) {}
                    .accessibilityIdentifier("activities.cancelDelete")
                Button("Supprimer", role: .destructive) {
                    Task { await viewModel.delete(activity) }
                }
                .accessibilityIdentifier("activities.confirmDelete")
            } message: { activity in
                if activity.source == .health {
                    Text("Elle reste dans l'app Santé, mais ZakFit l'ignorera : elle ne sera plus importée.", comment: "Suppression d'une séance importée de Santé : elle devient ignorée (RG33).")
                } else if activity.healthUUID != nil {
                    Text("Cette action est définitive. Sa copie dans Santé reste.", comment: "Suppression d'une séance saisie dans ZakFit et déjà copiée dans Santé : l'entraînement reste dans l'app Santé.")
                } else {
                    Text("Cette action est définitive.", comment: "Suppression d'une séance saisie dans ZakFit.")
                }
            }
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let error = viewModel.actionError {
            ErrorBanner(error: error)
        }
        if viewModel.saveNote == .healthCopyFailed {
            Label {
                Text("Séance enregistrée, mais pas copiée dans Santé.", comment: "Note discrète : l'écriture dans Santé a échoué après l'enregistrement.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "heart.slash")
            }
            .font(AppFont.footnote)
            .foregroundStyle(.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("activities.healthNote")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 160)
                .plainCardRow()
                .accessibilityIdentifier("activities.loading")
        case .failed(let error):
            VStack(spacing: Spacing.md) {
                ErrorBanner(error: error)
                Button("Réessayer") {
                    Task { await viewModel.load() }
                }
                .buttonStyle(.secondaryAction)
                .accessibilityIdentifier("activities.retry")
            }
            .plainCardRow()
        case .loaded:
            if viewModel.sections.isEmpty {
                EmptyActivities(hasFilters: viewModel.filters != ActivityFilters()) {
                    writeAccess.perform { editor = viewModel.makeEditor() }
                }
                .plainCardRow()
            }
            ForEach(viewModel.sections) { section in
                if let day = section.day {
                    DayLabel(day: day, today: viewModel.today)
                        .font(AppFont.subheadlineEmphasized)
                        .foregroundStyle(.textSecondary)
                        .padding(.top, Spacing.xs)
                        .accessibilityAddTraits(.isHeader)
                        .plainCardRow()
                }
                ForEach(section.activities) { activity in
                    ActivityRow(
                        activity: activity,
                        type: viewModel.categories.type(id: activity.typeID),
                        isDeleting: viewModel.deletingActivityID == activity.id
                    )
                    .plainCardRow()
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Supprimer", systemImage: "trash", role: .destructive) {
                            writeAccess.perform {
                                viewModel.clearMessages()
                                pendingDeletion = activity
                            }
                        }
                        .accessibilityIdentifier("activities.delete")
                        Button("Modifier", systemImage: "pencil") {
                            writeAccess.perform { editor = viewModel.makeEditor(for: activity) }
                        }
                        .tint(.gray)
                        .accessibilityIdentifier("activities.edit")
                    }
                    .contextMenu {
                        Button("Modifier", systemImage: "pencil") {
                            writeAccess.perform { editor = viewModel.makeEditor(for: activity) }
                        }
                        Button("Supprimer", systemImage: "trash", role: .destructive) {
                            writeAccess.perform {
                                viewModel.clearMessages()
                                pendingDeletion = activity
                            }
                        }
                    }
                }
            }
            if viewModel.hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                    .plainCardRow()
                    .task { await viewModel.loadMore() }
                    .accessibilityIdentifier("activities.loadingMore")
            }
        }
    }
}

private extension View {
    // Ligne de liste sans séparateur ni fond, aux marges de l'écran, limitée à 640 pt comme les autres écrans.
    func plainCardRow() -> some View {
        frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .listRowInsets(EdgeInsets(top: 6, leading: Spacing.screenMargin, bottom: 6, trailing: Spacing.screenMargin))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

// Carte « Cette semaine » : minutes, séances et kcal brûlées de la semaine ISO (RG38, RG40).
private struct WeekSummaryCard: View {
    let summary: ActivityWeekSummary?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("Cette semaine")
                .font(AppFont.headline)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Spacing.md) { figures }
                VStack(alignment: .leading, spacing: Spacing.xs) { figures }
            }
            if summary?.isIncomplete == true {
                Text("Total incomplet : une séance n'a pas de calories.", comment: "Carte de la semaine : une séance a des kcal non renseignées (RG31).")
                    .font(AppFont.caption)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("activities.week")
    }

    @ViewBuilder
    private var figures: some View {
        figure(value: summary.map { "\($0.minutes)" }, unit: Text("min", comment: "Unité : minutes, carte de la semaine."))
            .frame(maxWidth: .infinity, alignment: .leading)
        figure(value: summary.map { "\($0.sessions)" }, unit: sessionsUnit)
            .frame(maxWidth: .infinity, alignment: .leading)
        figure(value: summary.map { NutritionFormat.kcal($0.kcal) }, unit: Text("kcal brûlées", comment: "Unité : kcal brûlées, carte de la semaine."))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // « 0 séance », « 1 séance », « 2 séances » : singulier en dessous de 2, comme en français.
    private var sessionsUnit: Text {
        if (summary?.sessions ?? 0) < 2 {
            Text("séance", comment: "Unité : nombre de séances (0 ou 1), carte de la semaine.")
        } else {
            Text("séances", comment: "Unité : nombre de séances, carte de la semaine.")
        }
    }

    private func figure(value: String?, unit: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
            Text(verbatim: value ?? "–")
                .numberFont(.medium)
                .foregroundStyle(.textPrimary)
            unit
                .font(AppFont.subheadline)
                .foregroundStyle(.textSecondary)
        }
        .fixedSize()
    }
}

// Capsules de catégorie : « Toutes », puis les catégories du référentiel.
private struct CategoryPills: View {
    let viewModel: ActivitiesViewModel

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: Spacing.xs) {
                HStack(spacing: Spacing.xs) {
                    FilterPill(Text("Toutes", comment: "Capsule de catégorie : toutes les séances."), isSelected: viewModel.filters.categoryID == nil) {
                        viewModel.selectCategory(nil)
                    }
                    .accessibilityIdentifier("activities.category.all")
                    ForEach(viewModel.categories) { category in
                        FilterPill(Text(verbatim: category.name.localized), isSelected: viewModel.filters.categoryID == category.id) {
                            viewModel.selectCategory(category.id)
                        }
                        .accessibilityIdentifier("activities.category.\(category.code)")
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}

// Menus période, durée minimale et tri (RG32).
private struct FilterMenus: View {
    @Bindable var viewModel: ActivitiesViewModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.xs) {
                FilterMenu(title: Text(viewModel.filters.period.title)) {
                    Picker(selection: $viewModel.filters.period) {
                        ForEach(ActivityPeriod.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Text("Période")
                    }
                }
                .accessibilityIdentifier("activities.period")
                FilterMenu(title: Text(viewModel.filters.minDuration.title)) {
                    Picker(selection: $viewModel.filters.minDuration) {
                        ForEach(ActivityMinDuration.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Text("Durée minimale")
                    }
                }
                .accessibilityIdentifier("activities.minDuration")
                FilterMenu(title: Text("Tri : \(String(localized: viewModel.filters.sort.title))", comment: "Menu du tri des séances : tri choisi.")) {
                    Picker(selection: $viewModel.filters.sort) {
                        ForEach(ActivitySort.allCases) { Text($0.title).tag($0) }
                    } label: {
                        Text("Tri")
                    }
                }
                .accessibilityIdentifier("activities.sort")
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}

private struct FilterMenu<Content: View>: View {
    let title: Text
    @ViewBuilder let content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: Spacing.xxs) {
                title
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(AppFont.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(AppFont.subheadline)
            .foregroundStyle(.textPrimary)
            .padding(.horizontal, Spacing.sm)
            .frame(minHeight: 32)
            .glassEffect(.regular.interactive(), in: .capsule)
            .padding(.vertical, (Metrics.minTapTarget - 32) / 2)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// Une séance : illustration du type (pictogramme de la catégorie à défaut), nom, « 45 min · Difficile · Santé » (cœur si Santé, RG33), kcal.
struct ActivityRow: View {
    let activity: Activity
    // Type du référentiel chargé, nil si archivé : difficulté et illustration.
    let type: ActivityType?
    let isDeleting: Bool

    var body: some View {
        HStack(spacing: Spacing.sm) {
            ActivityPicture(compendiumCode: type?.compendiumCode, categoryCode: activity.categoryCode)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: activity.typeName.localized)
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
                    if activity.source == .health {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(.statusDanger)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isDeleting {
                ProgressView()
            } else {
                kcalText
                    .font(AppFont.headline)
                    .foregroundStyle(activity.kcal == nil ? .textTertiary : .textPrimary)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
        .frame(minHeight: 64)
        .card(padding: 0)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("activities.row")
    }

    private var kcalText: Text {
        if let kcal = activity.kcal {
            Text("\(NutritionFormat.kcal(kcal)) kcal", comment: "Énergie, en kilocalories.")
        } else {
            Text("– kcal", comment: "Séance sans calories (RG31).")
        }
    }

    // « 45 min · Difficile · Santé », « 50 min · Modérée · estimé » ; « sans calories » si inconnues.
    private var detail: String {
        var parts = [String(localized: "\(activity.durationMin) min", comment: "Durée d'une séance, en minutes.")]
        if let difficulty = type?.difficulty { parts.append(String(localized: difficulty.title)) }
        if activity.source == .health {
            parts.append(String(localized: "Santé", comment: "Séance importée de l'app Santé (RG33)."))
        }
        switch activity.kcalStatus {
        case .estimated:
            parts.append(String(localized: "estimé", comment: "Calories estimées par MET (RG31)."))
        case .unknown:
            parts.append(String(localized: "sans calories", comment: "Calories non renseignées (RG31)."))
        case .entered:
            break
        }
        return parts.joined(separator: " · ")
    }
}

// Pictogramme d'une catégorie, par son code (référentiel de l'API).
enum ActivityIcon {
    static func name(categoryCode: String) -> String {
        switch categoryCode {
        case "cardio": "figure.run"
        case "walking": "figure.walk"
        case "strength": "dumbbell.fill"
        case "sports": "sportscourt.fill"
        case "yoga": "figure.yoga"
        default: "figure.mixed.cardio"
        }
    }
}

// Liste vide : première séance, ou aucun résultat pour les filtres choisis.
private struct EmptyActivities: View {
    let hasFilters: Bool
    let add: () -> Void

    var body: some View {
        VStack(spacing: Spacing.sm) {
            ScaledPictogramView(.activity, size: PictogramSize.emptyState, relativeTo: .largeTitle)
            if hasFilters {
                Text("Aucune séance pour ces filtres.")
                    .font(AppFont.body)
                    .foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.center)
            } else {
                Text("Aucune séance pour l'instant.")
                    .font(AppFont.body)
                    .foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.center)
                Button(action: add) {
                    Label("Ajouter une séance", systemImage: "plus")
                        .font(AppFont.headline)
                        .foregroundStyle(.textTint)
                        .frame(minHeight: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                // Dans une List, un bouton sans style rendrait toute la ligne touchable.
                .buttonStyle(.borderless)
                .accessibilityIdentifier("activities.empty.add")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.xl)
        .accessibilityIdentifier("activities.empty")
    }
}

#if DEBUG
#Preview("Activities, light") {
    let environment = AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample))
    ActivitiesView(viewModel: ActivitiesViewModel(
        repository: environment.activityRepository,
        healthService: environment.healthService,
        clock: environment.clock,
        session: environment.session
    ))
}

#Preview("Activities, dark") {
    let environment = AppEnvironment.preview(signedIn: true, sessionState: .signedIn(.sample))
    ActivitiesView(viewModel: ActivitiesViewModel(
        repository: environment.activityRepository,
        healthService: environment.healthService,
        clock: environment.clock,
        session: environment.session
    ))
    .preferredColorScheme(.dark)
}
#endif
