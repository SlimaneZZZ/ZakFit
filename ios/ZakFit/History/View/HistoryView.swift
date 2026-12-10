import SwiftUI

// Écran Historique (Figma History 29:831) : segmenté Semaine / Mois, période avec chevrons, graphique
// « consommé contre brûlé » (D3) et son résumé, puis la liste des jours, chacun vers Day detail.
// Le bouton calendrier ouvre la feuille Date range (39:1091) : une date pousse Day detail, une plage remplace la période (U5).
struct HistoryView: View {
    @State private var viewModel: HistoryViewModel
    @State private var path: [LocalDate] = []
    @State private var showsDateRange = false
    // Jour choisi dans la feuille : poussé une fois la feuille fermée.
    @State private var pendingDay: LocalDate?
    // Feuille d'export ouverte (nil : fermée).
    @State private var export: ExportViewModel?
    @Environment(\.historyService) private var historyService
    @Environment(SessionStore.self) private var sessionStore

    init(viewModel: HistoryViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    WideScreenTitle("Historique")
                    scopePicker
                    PeriodBar(viewModel: viewModel)
                    content
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.bottom, Spacing.lg)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(.bgGrouped)
            .navigationTitle("Historique")
            .wideScreenTitleBar()
            .toolbar {
                // Export CSV de la période affichée (UC27) ; pendant la visite, l'alerte « Créer un compte ».
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if sessionStore.canWrite() {
                            export = ExportViewModel(service: historyService, session: sessionStore,
                                                     from: viewModel.window.from, to: min(viewModel.window.to, viewModel.today))
                        }
                    } label: {
                        Label("Exporter en CSV", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("history.export")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsDateRange = true
                    } label: {
                        Label("Choisir une période", systemImage: "calendar")
                    }
                    .accessibilityIdentifier("history.dateRange")
                }
            }
            // À chaque apparition de l'onglet et à chaque changement de période (U8).
            .task(id: viewModel.window) {
                await viewModel.load()
            }
            .refreshable {
                await viewModel.load()
            }
            .navigationDestination(for: LocalDate.self) { date in
                DayDetailView(date: date)
            }
            .sheet(item: $export) { export in
                ExportSheet(viewModel: export)
            }
            .sheet(isPresented: $showsDateRange, onDismiss: {
                if let day = pendingDay {
                    pendingDay = nil
                    path.append(day)
                }
            }) {
                DateRangeSheet(today: viewModel.today, timeZone: viewModel.timeZone) { choice in
                    switch choice {
                    case .day(let day):
                        pendingDay = day
                    case .range(let from, let to):
                        viewModel.showRange(from: from, to: to)
                    }
                    showsDateRange = false
                }
            }
        }
    }

    private var scopePicker: some View {
        Picker(
            "Période",
            // Pendant une plage choisie, aucun segment n'est actif : en toucher un revient à cette période.
            selection: Binding<HistoryViewModel.Scope?>(
                get: { viewModel.window.isRange ? nil : viewModel.scope },
                set: { scope in if let scope { viewModel.setScope(scope) } }
            )
        ) {
            Text("Semaine").tag(Optional(HistoryViewModel.Scope.week))
            Text("Mois").tag(Optional(HistoryViewModel.Scope.month))
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("history.scope")
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 240)
                .accessibilityIdentifier("history.loading")
        case .failed(let error):
            VStack(spacing: Spacing.md) {
                ErrorBanner(error: error)
                Button("Réessayer") {
                    Task { await viewModel.load() }
                }
                .buttonStyle(.secondaryAction)
                .accessibilityIdentifier("history.retry")
            }
        case .loaded:
            if let error = viewModel.refreshError {
                ErrorBanner(error: error)
            }
            if let summary = viewModel.summary {
                HistoryChartCard(viewModel: viewModel, summary: summary)
                if summary.groupBy == .day {
                    DayList(viewModel: viewModel)
                } else {
                    WeekList(viewModel: viewModel)
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 240)
            }
        }
    }
}

// Navigation de période : « ‹ 7 – 13 décembre › », ou la plage choisie et un bouton pour revenir à la période.
private struct PeriodBar: View {
    let viewModel: HistoryViewModel

    var body: some View {
        let title = HistoryFormat.windowTitle(viewModel.window, today: viewModel.today, timeZone: viewModel.timeZone)
        HStack(spacing: Spacing.xs) {
            if viewModel.window.isRange {
                Text(verbatim: title)
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, Spacing.sm)
                    .accessibilityIdentifier("history.periodTitle")
                Button {
                    viewModel.leaveRange()
                } label: {
                    Label(
                        viewModel.scope == .week ? "Revenir à la semaine" : "Revenir au mois",
                        systemImage: "xmark"
                    )
                    .labelStyle(.iconOnly)
                    .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                    .contentShape(.rect)
                }
                .accessibilityIdentifier("history.leaveRange")
            } else {
                Button {
                    viewModel.showPrevious()
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .accessibilityLabel(Text(viewModel.scope == .week ? "Semaine précédente" : "Mois précédent"))
                .accessibilityIdentifier("history.previous")

                Text(verbatim: title)
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("history.periodTitle")

                Button {
                    viewModel.showNext()
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .disabled(!viewModel.canShowNext)
                .accessibilityLabel(Text(viewModel.scope == .week ? "Semaine suivante" : "Mois suivant"))
                .accessibilityIdentifier("history.next")
            }
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(.textPrimary)
        .buttonStyle(.plain)
        .padding(Spacing.xxs)
        .frame(minHeight: 52)
        .glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous))
    }
}

// Carte « Calories consommées » : légende, graphique, puis le résumé (U3) et les totaux de la période.
private struct HistoryChartCard: View {
    let viewModel: HistoryViewModel
    let summary: HistorySummary

    private var entries: [HistoryDayEntry] { viewModel.entries }

    private var targets: [Int] { HistoryRules.targets(entries) }

    private var bars: [HistoryChartBar] {
        let timeZone = viewModel.timeZone
        let today = viewModel.today
        if summary.groupBy == .day {
            let dense = entries.count > 7
            return entries.map { entry in
                let style: HistoryChartBar.Style = switch entry.status {
                case .future: .empty
                case .today: .current
                case .finished: entry.mealsCount > 0 ? .done : .empty
                }
                return HistoryChartBar(
                    id: entry.date.description,
                    axisLabel: dense
                        ? HistoryFormat.dayNumber(entry.date, timeZone: timeZone)
                        : HistoryFormat.weekdayInitial(entry.date, timeZone: timeZone),
                    spokenTitle: HistoryFormat.dayTitle(entry.date, today: today, timeZone: timeZone),
                    consumedKcal: entry.consumedKcal,
                    burnedKcal: entry.status == .future ? nil : entry.burnedKcal,
                    targetKcal: entry.targetKcal,
                    style: style
                )
            }
        }
        // Plage longue : une barre par semaine, sans ligne d'objectif (la cible se compare jour par jour).
        return summary.periods.compactMap { period in
            guard let start = period.start, let end = period.end else { return nil }
            let style: HistoryChartBar.Style = start > today ? .empty : (end >= today ? .current : .done)
            return HistoryChartBar(
                id: start.description,
                axisLabel: start.noon(in: timeZone).formatted(Date.FormatStyle(timeZone: timeZone).day().month(.abbreviated)),
                spokenTitle: HistoryFormat.rangeTitle(from: start, to: end, today: today, timeZone: timeZone),
                consumedKcal: period.consumed.kcal,
                burnedKcal: start > today ? nil : period.burnedKcal,
                targetKcal: nil,
                style: style
            )
        }
    }

    var body: some View {
        let bars = bars
        let isDaily = summary.groupBy == .day
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text("Calories consommées")
                .font(AppFont.headline)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            HistoryChartLegend(targets: isDaily ? targets : [])
            HistoryChart(bars: bars, targets: isDaily ? targets : [], axisStride: bars.count > 7 ? 7 : 1)
                .frame(height: 200)
            Divider().overlay(Color.borderSeparator)
            // Plage longue : la moyenne et les jours dans l'objectif viennent du second appel, par jour (H m3).
            if isDaily || viewModel.hasLongRangeStats {
                DailyStats(viewModel: viewModel)
            }
            TotalsLine(totals: summary.totals)
        }
        .card()
    }
}

// « 2 397 kcal en moyenne, jours terminés » et « 3 / 3 jours dans l'objectif » (U3).
private struct DailyStats: View {
    let viewModel: HistoryViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let goal = viewModel.goalDays
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.md))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: viewModel.average.map(NutritionFormat.kcal) ?? "–")
                    .numberFont(.medium)
                    .foregroundStyle(.textPrimary)
                Text("kcal en moyenne, jours terminés")
                    .font(AppFont.caption)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("history.average")

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: goal.withTarget > 0 ? "\(goal.inGoal) / \(goal.withTarget)" : "–")
                    .numberFont(.medium)
                    // Vert seulement si tous les jours comptés sont dans l'objectif (relecture S1).
                    .foregroundStyle(goal.withTarget > 0 && goal.inGoal == goal.withTarget ? Color.statusSuccessText : Color.textPrimary)
                Text("jours dans l'objectif")
                    .font(AppFont.caption)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("history.goalDays")
        }
    }
}

// Totaux de la période (US22) : kcal brûlées, séances, minutes.
private struct TotalsLine: View {
    let totals: HistoryPeriod

    var body: some View {
        let burned = NutritionFormat.kcal(totals.burnedKcal)
        Group {
            if totals.burnedIncomplete {
                Text("Brûlées \(burned) kcal (incomplet) · \(SessionCountText.string(totals.sessions)) · \(totals.activityMinutes) min", comment: "Totaux de la période : kcal brûlées (une séance sans calories), séances, minutes.")
            } else {
                Text("Brûlées \(burned) kcal · \(SessionCountText.string(totals.sessions)) · \(totals.activityMinutes) min", comment: "Totaux de la période : kcal brûlées, séances, minutes.")
            }
        }
        .font(AppFont.footnote)
        .foregroundStyle(.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("history.totals")
    }
}

enum SessionCountText {
    static func string(_ count: Int) -> String {
        switch count {
        case 0: String(localized: "aucune séance", comment: "Nombre de séances : zéro.")
        case 1: String(localized: "1 séance", comment: "Nombre de séances.")
        default: String(localized: "\(count) séances", comment: "Nombre de séances.")
        }
    }
}

// Liste « Jours » (U4) : du plus récent au plus ancien, aujourd'hui « en cours » ; chaque ligne pousse Day detail.
private struct DayList: View {
    let viewModel: HistoryViewModel

    var body: some View {
        let days = viewModel.listedDays
        if !days.isEmpty {
            DetailSectionTitle(text: Text("Jours"))
            VStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        Divider()
                            .overlay(Color.borderSeparator)
                            .padding(.leading, Spacing.md)
                    }
                    NavigationLink(value: entry.date) {
                        DayRow(entry: entry, title: HistoryFormat.dayTitle(entry.date, today: viewModel.today, timeZone: viewModel.timeZone))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("history.day.\(entry.date.description)")
                }
            }
            .card(padding: 0)
        }
    }
}

private struct DayRow: View {
    let entry: HistoryDayEntry
    let title: String

    var body: some View {
        HStack(spacing: Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                Text(verbatim: detail)
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
        .frame(minHeight: 56)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    // « 1 240 kcal · 45 min d'activité · en cours », « 2 380 kcal · aucune activité ».
    private var detail: String {
        var parts = [String(localized: "\(NutritionFormat.kcal(entry.consumedKcal)) kcal", comment: "Énergie, en kilocalories.")]
        if entry.activityMinutes > 0 {
            parts.append(String(localized: "\(entry.activityMinutes) min d'activité", comment: "Liste des jours : minutes de séances du jour."))
        } else {
            parts.append(String(localized: "aucune activité", comment: "Liste des jours : aucune séance ce jour-là."))
        }
        if entry.status == .today {
            parts.append(String(localized: "en cours", comment: "Jour d'aujourd'hui, pas encore terminé."))
        }
        return parts.joined(separator: " · ")
    }
}

// Plage longue lue par semaine : une ligne par semaine, sans lien (le détail se lit jour par jour).
private struct WeekList: View {
    let viewModel: HistoryViewModel

    var body: some View {
        let weeks = viewModel.listedWeeks
        if !weeks.isEmpty {
            DetailSectionTitle(text: Text("Semaines"))
            VStack(spacing: 0) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                    if index > 0 {
                        Divider()
                            .overlay(Color.borderSeparator)
                            .padding(.leading, Spacing.md)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        if let start = week.start, let end = week.end {
                            Text(verbatim: HistoryFormat.rangeTitle(from: start, to: end, today: viewModel.today, timeZone: viewModel.timeZone))
                                .font(AppFont.headline)
                                .foregroundStyle(.textPrimary)
                        }
                        Text("\(NutritionFormat.kcal(week.consumed.kcal)) kcal · \(week.activityMinutes) min d'activité", comment: "Liste des semaines : consommé et minutes de séances.")
                            .font(AppFont.footnote)
                            .foregroundStyle(.textSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.sm)
                    .accessibilityElement(children: .combine)
                }
            }
            .card(padding: 0)
        }
    }
}

#if DEBUG
#Preview("History, light") {
    let session = SessionStore.preview()
    HistoryView(
        viewModel: HistoryViewModel(service: HistoryService(apiClient: .preview), session: session)
    )
    .environment(session)
}

#Preview("History, dark") {
    let session = SessionStore.preview()
    HistoryView(
        viewModel: HistoryViewModel(service: HistoryService(apiClient: .preview), session: session)
    )
    .environment(session)
    .preferredColorScheme(.dark)
}
#endif
