import SwiftUI

// Onglet Aujourd'hui (Figma Dashboard 10:2, sombre 10:174) : en-tête, carte Calories, carte Macros,
// cartes d'alertes puis de conseils (décision D1), carte « Activité de la semaine » (décision D2).
// Pas de bouton appareil photo (U7) : la photo de repas (UC16) n'existe pas encore.
struct DashboardView: View {
    @State private var viewModel: DashboardViewModel
    @State private var editor: MealEditorViewModel?
    // Visite sans compte : le « + » ouvre l'alerte « Créer un compte ».
    @Environment(SessionStore.self) private var sessionStore

    init(viewModel: DashboardViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.md) {
                    DashboardHeader(date: viewModel.displayedDate) {
                        if sessionStore.canWrite() { editor = viewModel.makeMealEditor() }
                    }
                    content
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.bottom, Spacing.lg)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            // Fond sous la barre d'état (pas de barre de navigation ici) : le contenu qui défile ne passe pas sous l'heure.
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear
                    .frame(height: 0)
                    .background(Color.bgGrouped, ignoresSafeAreaEdges: .top)
            }
            .background(.bgGrouped)
            // L'en-tête de Figma (date au-dessus du titre) remplace la barre ; elle revient dans Day detail.
            .navigationTitle("Aujourd'hui")
            .toolbar(.hidden, for: .navigationBar)
            // À chaque apparition de l'onglet (US21) : un repas ajouté ailleurs apparaît au retour.
            .task {
                await viewModel.load()
            }
            .refreshable {
                await viewModel.load()
            }
            // Feuille fermée : le tableau de bord se relit, un repas a pu être ajouté.
            .sheet(item: $editor, onDismiss: { Task { await viewModel.load() } }) { editor in
                MealEditorView(viewModel: editor)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let error = viewModel.error {
            ErrorBanner(error: error)
                .accessibilityIdentifier("dashboard.error")
        }
        if let dashboard = viewModel.dashboard, let calories = viewModel.calorieSummary {
            CalorieCard(summary: calories)
            MacrosCard(dashboard: dashboard) {
                DayDetailView(date: dashboard.date)
            }
            ForEach(viewModel.insightCards) { card in
                InsightCardView(card: card)
            }
            ActivityCard(
                lines: viewModel.activityGoalLines,
                weekMinutes: dashboard.weekMinutes,
                isWeekly: viewModel.activityGoalsAreWeekly
            )
        } else if viewModel.error != nil {
            Button("Réessayer") {
                Task { await viewModel.load() }
            }
            .buttonStyle(.secondaryAction)
            .accessibilityIdentifier("dashboard.retry")
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
                .accessibilityIdentifier("dashboard.loading")
        }
    }
}

// Date du jour en capitales (fuseau du profil), titre « Aujourd'hui » et « + » (Meal editor).
private struct DashboardHeader: View {
    let date: LocalDate
    let addMeal: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                // Midi du jour dans le fuseau de l'iPhone : le jour du profil s'affiche tel quel.
                Text(date.noon(in: .current), format: .dateTime.weekday(.wide).day().month(.wide))
                    .textCase(.uppercase)
                    .font(AppFont.footnote.weight(.semibold))
                    .foregroundStyle(.textSecondary)
                    .accessibilityIdentifier("dashboard.date")
                Text("Aujourd'hui")
                    .font(AppFont.largeTitle)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: addMeal) {
                Image(systemName: "plus")
                    .font(.title3.weight(.semibold))
                    .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .tint(.accentDefault)
            .accessibilityLabel(Text("Ajouter un repas"))
            .accessibilityIdentifier("dashboard.addMeal")
        }
        .padding(.top, Spacing.xs)
    }
}

// MARK: - Carte Calories (10:37)

private struct CalorieCard: View {
    let summary: CalorieSummary
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .center, spacing: Spacing.md))
                : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.lg))
            layout {
                ring
                figures
            }
            .frame(maxWidth: .infinity)
            if let active = summary.activeEnergyKcal {
                Divider().overlay(Color.borderSeparator)
                Label {
                    Text("Énergie active (Santé) : \(DashboardFormat.whole(active)) kcal", comment: "Énergie active lue dans Santé, affichée à part (RG40).")
                } icon: {
                    Image(systemName: "heart.fill")
                }
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
                .accessibilityIdentifier("dashboard.activeEnergy")
            }
        }
        .card()
        // Conteneur : son identifiant ne remplace pas ceux des chiffres et des lignes qu'il contient.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dashboard.calories")
    }

    private var ringSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 260 : 160
    }

    private var ring: some View {
        ProgressRing(progress: summary.progress, tint: summary.excessKcal == nil ? .accentDefault : .statusDanger, lineWidth: 14) {
            VStack(spacing: 2) {
                Text(verbatim: DashboardFormat.whole(summary.consumedKcal))
                    .numberFont(.large)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Group {
                    if let target = summary.targetKcal {
                        Text("sur \(DashboardFormat.whole(Decimal(target))) kcal", comment: "Centre de l'anneau : cible du jour.")
                    } else {
                        Text(verbatim: "kcal")
                    }
                }
                .font(AppFont.caption)
                .foregroundStyle(.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 18)
        }
        // Aux tailles d'accessibilité, l'anneau est seul sur sa ligne : il grandit pour garder « sur 2 440 kcal » entier.
        .frame(width: ringSize, height: ringSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ringLabel)
        .accessibilityIdentifier("dashboard.ring")
    }

    private var ringLabel: Text {
        let consumed = DashboardFormat.whole(summary.consumedKcal)
        if let target = summary.targetKcal {
            return Text("\(consumed) kcal sur \(DashboardFormat.whole(Decimal(target))) kcal", comment: "Anneau des calories lu par VoiceOver : consommé et cible.")
        }
        return Text("\(consumed) kcal", comment: "Énergie, en kilocalories.")
    }

    private var figures: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            CalorieFigure(label: Text("Consommées"), kcal: summary.consumedKcal)
                .accessibilityIdentifier("dashboard.consumed")
            CalorieFigure(label: Text("Brûlées"), kcal: summary.burned.kcal, isIncomplete: summary.burned.incomplete)
                .accessibilityIdentifier("dashboard.burned")
            if let remaining = summary.remainingKcal {
                CalorieFigure(label: Text("Restantes"), kcal: remaining, valueStyle: .statusSuccessText)
                    .accessibilityIdentifier("dashboard.remaining")
            } else if let excess = summary.excessKcal {
                CalorieFigure(label: Text("Dépassement"), kcal: excess, valueStyle: .statusDangerText, labelStyle: .statusDangerText)
                    .accessibilityIdentifier("dashboard.excess")
            }
        }
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
    }
}

// « Consommées / 1 240 kcal » : libellé discret, chiffre arrondi en gras.
private struct CalorieFigure: View {
    let label: Text
    let kcal: Decimal
    var isIncomplete = false
    var valueStyle: Color = .textPrimary
    var labelStyle: Color = .textSecondary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.xxs) {
                label
                    .font(AppFont.footnote)
                    .foregroundStyle(labelStyle)
                if isIncomplete {
                    Text("incomplet", comment: "Total des kcal brûlées : une séance n'a pas de calories (RG31).")
                        .font(AppFont.captionEmphasized)
                        .foregroundStyle(.statusWarningText)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
                Text(verbatim: DashboardFormat.whole(kcal))
                    .numberFont(.medium)
                    .foregroundStyle(valueStyle)
                Text(verbatim: "kcal")
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Carte Macros (10:60)

private struct MacrosCard<Destination: View>: View {
    let dashboard: Dashboard
    @ViewBuilder let destination: () -> Destination
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text("Macros")
                    .font(AppFont.headline)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                // « Détail » (U6) : Day detail d'aujourd'hui.
                NavigationLink(destination: destination) {
                    Text("Détail")
                        .font(AppFont.subheadlineEmphasized)
                        .foregroundStyle(.accentStrong)
                        .frame(minHeight: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .accessibilityHint(Text("Détail du jour"))
                .accessibilityIdentifier("dashboard.macros.detail")
            }
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.sm))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.xs))
            layout {
                if dashboard.macros.isEmpty {
                    // Sans objectif (U10) : les grammes consommés, sans pourcentage.
                    ForEach(Macro.allCases, id: \.self) { macro in
                        MacroGrams(macro: macro, grams: grams(of: macro))
                    }
                } else {
                    ForEach(dashboard.macros) { progress in
                        MacroRing(progress: progress, isCompact: dynamicTypeSize.isAccessibilitySize)
                    }
                }
            }
        }
        .card()
        .accessibilityIdentifier("dashboard.macros")
    }

    private func grams(of macro: Macro) -> Decimal {
        switch macro {
        case .protein: dashboard.consumed.proteinG
        case .carbs: dashboard.consumed.carbsG
        case .fat: dashboard.consumed.fatG
        }
    }
}

// Macro Ring (8:122) : « 67 % », le nom et « 62 / 92 g ».
private struct MacroRing: View {
    let progress: DashboardMacro
    let isCompact: Bool

    var body: some View {
        let percent = DashboardFormat.percent(progress.percent)
        let ring = ProgressRing(progress: DashboardFormat.double(progress.percent) / 100, tint: progress.macro.color, lineWidth: 8) {
            Text("\(percent) %", comment: "Pourcentage de l'objectif d'une macro.")
                .font(AppFont.captionEmphasized)
                .foregroundStyle(.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(width: 72, height: 72)
        let labels = VStack(alignment: isCompact ? .leading : .center, spacing: 2) {
            Text(progress.macro.title)
                .font(AppFont.subheadlineEmphasized)
                .foregroundStyle(.textPrimary)
            Text("\(DashboardFormat.whole(progress.consumedG)) / \(progress.targetG.formatted()) g", comment: "Macro : grammes consommés / objectif.")
                .font(AppFont.caption)
                .foregroundStyle(.textSecondary)
                .monospacedDigit()
        }
        Group {
            if isCompact {
                HStack(spacing: Spacing.sm) { ring; labels }
            } else {
                VStack(spacing: Spacing.xs) { ring; labels }
                    .frame(maxWidth: .infinity)
            }
        }
        .multilineTextAlignment(isCompact ? .leading : .center)
        // Étiquette explicite : VoiceOver ne lit pas la barre oblique de « 62 / 92 g » (relecture m3).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(
            "\(String(localized: progress.macro.title)), \(percent) pour cent de l'objectif, \(DashboardFormat.whole(progress.consumedG)) grammes sur \(progress.targetG.formatted())",
            comment: "VoiceOver d'un anneau de macro : nom, pourcentage, grammes consommés et objectif."
        ))
        .accessibilityIdentifier("dashboard.macro.\(progress.macro.rawValue)")
    }
}

// Sans objectif : pastille de couleur, nom et grammes.
private struct MacroGrams: View {
    let macro: Macro
    let grams: Decimal

    var body: some View {
        VStack(spacing: 2) {
            Circle()
                .fill(macro.color)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(macro.title)
                .font(AppFont.subheadlineEmphasized)
                .foregroundStyle(.textPrimary)
            Text("\(DashboardFormat.whole(grams)) g", comment: "Macro consommée, en grammes.")
                .font(AppFont.caption)
                .foregroundStyle(.textSecondary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dashboard.macro.\(macro.rawValue)")
    }
}

// MARK: - Alertes et conseils (D1, Insight Card 10:86)

private struct InsightCardView: View {
    let card: InsightCard

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            Image(systemName: icon)
                .foregroundStyle(iconStyle)
                .accessibilityHidden(true)
            Text(card.text)
                .font(AppFont.headline)
                .foregroundStyle(textStyle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.md)
        .background(background, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private var icon: String {
        switch card.style {
        case .danger: "exclamationmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .advice: "sparkles"
        }
    }

    private var iconStyle: Color {
        switch card.style {
        case .danger: .statusDangerText
        case .warning: .statusWarningText
        case .advice: .accentStrong
        }
    }

    private var textStyle: Color {
        switch card.style {
        case .danger: .statusDangerText
        case .warning: .statusWarningText
        case .advice: .textPrimary
        }
    }

    private var background: Color {
        switch card.style {
        case .danger: .statusDangerSoft
        case .warning: .statusWarningSoft
        case .advice: .accentSoft
        }
    }

    private var identifier: String {
        switch card.style {
        case .danger, .warning: "dashboard.alert"
        case .advice: "dashboard.advice"
        }
    }
}

// MARK: - Activité de la semaine (10:97)

private struct ActivityCard: View {
    let lines: [ActivityGoalLine]
    let weekMinutes: Int
    let isWeekly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            Group {
                if isWeekly {
                    Text("Activité de la semaine")
                } else {
                    Text("Objectifs d'activité")
                }
            }
            .font(AppFont.headline)
            .foregroundStyle(.textPrimary)
            .accessibilityAddTraits(.isHeader)

            if lines.isEmpty {
                // Sans objectif : les minutes de toutes les séances de la semaine.
                Text("\(weekMinutes) min cette semaine", comment: "Minutes de toutes les séances de la semaine, sans objectif d'activité.")
                    .font(AppFont.body)
                    .foregroundStyle(.textSecondary)
                    .monospacedDigit()
                    .accessibilityIdentifier("dashboard.weekMinutes")
            } else {
                ForEach(lines) { line in
                    ActivityGoalBar(line: line)
                }
            }
        }
        .card()
        .accessibilityIdentifier("dashboard.activity")
    }
}

private struct ActivityGoalBar: View {
    let line: ActivityGoalLine

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer(minLength: Spacing.xs)
                    figures
                }
                VStack(alignment: .leading, spacing: 2) {
                    title
                    figures
                }
            }
            ProgressView(value: line.fraction)
                .tint(.accentDefault)
                .accessibilityHidden(true)
            if let remaining = line.remaining {
                ActivityAmountText.remaining(remaining, metric: line.goal.metric)
                    .font(AppFont.footnote)
                    .foregroundStyle(.textSecondary)
            } else {
                Label {
                    Text("Objectif atteint", comment: "Objectif d'activité atteint sur sa période.")
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                }
                .font(AppFont.footnote.weight(.semibold))
                .foregroundStyle(.statusSuccessText)
            }
            if let suggestion = line.suggestion {
                Label {
                    Text(suggestion)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "figure.walk")
                }
                .font(AppFont.footnote)
                .foregroundStyle(.textPrimary)
                .accessibilityIdentifier("dashboard.activitySuggestion")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dashboard.activityGoal")
    }

    private var title: some View {
        Text(verbatim: line.title)
            .font(AppFont.subheadline)
            .foregroundStyle(.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var figures: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
            Text(verbatim: DashboardFormat.whole(line.goal.achievedValue))
                .numberFont(.medium)
                .foregroundStyle(.textPrimary)
            ActivityAmountText.target(line.goal.targetValue, metric: line.goal.metric)
                .font(AppFont.footnote)
                .foregroundStyle(.textSecondary)
        }
        .lineLimit(1)
    }
}

// Quantités d'un objectif d'activité, dans l'unité de sa métrique.
enum ActivityAmountText {
    static func target(_ value: Int, metric: GoalMetric) -> Text {
        switch metric {
        case .minutes: Text("/ \(value.formatted()) min", comment: "Cible d'un objectif d'activité en minutes.")
        case .kcal: Text("/ \(value.formatted()) kcal", comment: "Cible d'un objectif d'activité en kcal.")
        case .sessions: Text("/ \(value) séances", comment: "Cible d'un objectif d'activité en séances.")
        }
    }

    static func remaining(_ value: Decimal, metric: GoalMetric) -> Text {
        switch metric {
        case .minutes: Text("Encore \(DashboardFormat.whole(value)) min", comment: "Reste à faire pour un objectif d'activité en minutes.")
        case .kcal: Text("Encore \(DashboardFormat.whole(value)) kcal", comment: "Reste à faire pour un objectif d'activité en kcal.")
        case .sessions: Text("Encore \(NSDecimalNumber(decimal: value.rounded(scale: 0)).intValue) séances", comment: "Reste à faire pour un objectif d'activité en séances.")
        }
    }
}

#if DEBUG
#Preview("Dashboard, light") {
    DashboardPreview()
}

#Preview("Dashboard, dark") {
    DashboardPreview()
        .preferredColorScheme(.dark)
}

private struct DashboardPreview: View {
    let session = SessionStore.preview()

    var body: some View {
        DashboardView(viewModel: DashboardViewModel(
            service: DashboardService(apiClient: .preview),
            activityService: ActivityService(apiClient: .preview),
            mealService: MealService(apiClient: .preview),
            foodService: FoodService(apiClient: .preview),
            session: session
        ))
        .environment(session)
    }
}
#endif
