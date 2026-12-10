import SwiftUI

// Day detail (Figma 29:981), poussé depuis l'Historique, la feuille Date range ou le lien « Détail » du tableau de bord.
// Calories (anneau 120 pt, statut U12, macros en grammes, kcal brûlées), puis les repas et les séances du jour,
// la pesée et l'énergie active de Santé si l'API les renvoie (U9). Pas d'heure de repas (décision Q1).
struct DayDetailView: View {
    let date: LocalDate
    @Environment(SessionStore.self) private var sessionStore
    @Environment(\.historyService) private var historyService
    @Environment(\.activityService) private var activityService

    var body: some View {
        DayDetailContent(date: date, historyService: historyService, activityService: activityService, session: sessionStore)
    }
}

private struct DayDetailContent: View {
    let date: LocalDate
    @State private var viewModel: DayDetailViewModel

    init(date: LocalDate, historyService: HistoryService, activityService: ActivityService, session: SessionStore) {
        self.date = date
        _viewModel = State(initialValue: DayDetailViewModel(
            date: date,
            service: historyService,
            activityService: activityService,
            session: session
        ))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.md) {
                content
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(.bgGrouped)
        .navigationTitle(HistoryFormat.dayTitle(date, today: viewModel.today, timeZone: viewModel.timeZone))
        .navigationBarTitleDisplayMode(.large)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .accessibilityIdentifier("dayDetail.screen")
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
                .accessibilityIdentifier("dayDetail.loading")
        case .failed(let error):
            VStack(spacing: Spacing.md) {
                ErrorBanner(error: error)
                Button("Réessayer") {
                    Task { await viewModel.load() }
                }
                .buttonStyle(.secondaryAction)
                .accessibilityIdentifier("dayDetail.retry")
            }
        case .loaded(let day):
            if let error = viewModel.refreshError {
                ErrorBanner(error: error)
            }
            DayCaloriesCard(viewModel: viewModel, day: day)
            if day.isEmpty {
                ContentUnavailableView {
                    Label { Text("Rien de saisi ce jour-là") } icon: { ScaledPictogramView(.calendar, size: PictogramSize.emptyState, relativeTo: .largeTitle) }
                } description: {
                    Text("Aucun repas ni aucune séance pour ce jour.")
                }
                .accessibilityIdentifier("dayDetail.empty")
            }
            if !day.meals.isEmpty {
                DetailSectionTitle(text: Text("Repas"))
                VStack(spacing: 0) {
                    ForEach(Array(day.meals.enumerated()), id: \.element.id) { index, meal in
                        if index > 0 {
                            Divider()
                                .overlay(Color.borderSeparator)
                                .padding(.leading, Spacing.md)
                        }
                        FoodRow(
                            name: String(localized: meal.mealType.title),
                            detail: FoodCountText.text(meal.lines.count),
                            energy: Text("\(NutritionFormat.kcal(meal.totals.kcal)) kcal", comment: "Énergie, en kilocalories."),
                            ciqualCode: meal.lines.first(where: { $0.ciqualCode != nil })?.ciqualCode
                        )
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("dayDetail.meal.\(meal.mealType.rawValue)")
                    }
                }
                .padding(.vertical, Spacing.xxs)
                .card(padding: 0)
            }
            if !day.activities.isEmpty {
                DetailSectionTitle(text: Text("Activités"))
                ForEach(day.activities) { activity in
                    ActivityRow(activity: activity, type: viewModel.type(of: activity), isDeleting: false)
                }
            }
            if day.weighIn != nil || day.activeEnergyKcal != nil {
                HealthExtras(weighIn: day.weighIn, activeEnergyKcal: day.activeEnergyKcal)
            }
        }
    }
}

// « 4 aliments », « 1 aliment ».
enum FoodCountText {
    static func text(_ count: Int) -> Text {
        if count == 1 {
            Text("1 aliment", comment: "Repas d'un seul aliment.")
        } else {
            Text("\(count) aliments", comment: "Nombre d'aliments d'un repas.")
        }
    }
}

struct DetailSectionTitle: View {
    let text: Text

    var body: some View {
        text
            .font(AppFont.headline)
            .foregroundStyle(.textPrimary)
            .padding(.top, Spacing.xs)
            .accessibilityAddTraits(.isHeader)
    }
}

// Carte Calories : anneau « 2 520 sur 2 440 », statut, macros en grammes, kcal brûlées.
private struct DayCaloriesCard: View {
    let viewModel: DayDetailViewModel
    let day: HistoryDay
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var target: DayCalorieTarget? { day.calorieTarget }

    private var progress: Double {
        guard let target, target.kcal > 0 else { return 0 }
        return NSDecimalNumber(decimal: day.consumed.kcal).doubleValue / Double(target.kcal)
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.md))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.md))
        layout {
            ProgressRing(progress: progress, tint: ringTint, lineWidth: 10) {
                VStack(spacing: 0) {
                    Text(verbatim: NutritionFormat.kcal(day.consumed.kcal))
                        .numberFont(.medium)
                        .foregroundStyle(.textPrimary)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Group {
                        if let target {
                            Text("sur \(NutritionFormat.kcal(Decimal(target.kcal)))", comment: "Sous le consommé : « sur 2 440 » (cible du jour).")
                        } else {
                            Text("kcal", comment: "Unité sous le consommé, sans objectif.")
                        }
                    }
                    .font(AppFont.caption)
                    .foregroundStyle(.textSecondary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                }
            }
            .frame(width: 120, height: 120)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("dayDetail.ring")

            VStack(alignment: .leading, spacing: Spacing.xs) {
                statusText
                    .font(AppFont.headline)
                    .accessibilityIdentifier("dayDetail.status")
                // Une ligne si elle tient (Figma), sinon une macro par ligne.
                ViewThatFits(in: .horizontal) {
                    macrosText
                        .lineLimit(1)
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Macro.allCases, id: \.self) { macro in
                            Text(verbatim: macroLine(macro))
                        }
                    }
                }
                .font(AppFont.subheadline)
                .foregroundStyle(.textSecondary)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("dayDetail.macros")
                burnedText
                    .font(AppFont.subheadline)
                    .foregroundStyle(.textSecondary)
                    .accessibilityIdentifier("dayDetail.burned")
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
    }

    private var ringTint: Color {
        switch viewModel.status {
        case .inGoal: .statusSuccessText
        case .outOfGoal: .statusWarning
        case .inProgress, nil: .accentDefault
        }
    }

    @ViewBuilder
    private var statusText: some View {
        if let percent = viewModel.displayedPercent {
            Text("\(NutritionFormat.kcal(Decimal(percent))) % de l'objectif", comment: "Day detail : consommé en pourcentage de la cible du jour.")
                .foregroundStyle(statusColor)
        } else {
            Text("Pas d'objectif ce jour-là", comment: "Day detail : jour sans objectif calorique.")
                .foregroundStyle(.textSecondary)
        }
    }

    private var statusColor: Color {
        switch viewModel.status {
        case .inGoal: .statusSuccessText
        case .outOfGoal: .statusWarningText
        case .inProgress, nil: .textPrimary
        }
    }

    private func grams(_ macro: Macro) -> Decimal {
        switch macro {
        case .protein: day.consumed.proteinG
        case .carbs: day.consumed.carbsG
        case .fat: day.consumed.fatG
        }
    }

    // « Protéines 98 g ».
    private func macroLine(_ macro: Macro) -> String {
        String(localized: "\(String(localized: macro.title)) \(NutritionFormat.grams(grams(macro))) g", comment: "Day detail : une macro et ses grammes du jour.")
    }

    // « Protéines 98 g · Glucides 301 g · Lipides 97 g ».
    private var macrosText: Text {
        let consumed = day.consumed
        let protein = String(localized: Macro.protein.title)
        let carbs = String(localized: Macro.carbs.title)
        let fat = String(localized: Macro.fat.title)
        return Text(
            "\(protein) \(NutritionFormat.grams(consumed.proteinG)) g · \(carbs) \(NutritionFormat.grams(consumed.carbsG)) g · \(fat) \(NutritionFormat.grams(consumed.fatG)) g",
            comment: "Day detail : grammes de protéines, glucides et lipides du jour."
        )
    }

    // « Brûlées : 180 kcal (estimé) », « · incomplet » si une séance n'a pas de calories (RG31).
    private var burnedText: Text {
        let kcal = NutritionFormat.kcal(day.burned.kcal)
        var text = String(localized: "Brûlées : \(kcal) kcal", comment: "Day detail : kcal brûlées par les séances du jour (RG40).")
        if viewModel.burnedIsEstimated {
            text += " " + String(localized: "(estimé)", comment: "Kcal brûlées dont une part est estimée (RG31).")
        }
        if day.burned.incomplete {
            text += " · " + String(localized: "incomplet", comment: "Kcal brûlées : une séance n'a pas de calories (RG31).")
        }
        return Text(verbatim: text)
    }
}

// Pesée et énergie active de Santé, à part (RG40, U9).
private struct HealthExtras: View {
    let weighIn: WeighIn?
    let activeEnergyKcal: Decimal?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if let weighIn {
                Label {
                    Text("Pesée : \(weighIn.weightKg.rounded(scale: 1).formatted(.number.precision(.fractionLength(1)))) kg", comment: "Day detail : pesée du jour, en kilos.")
                } icon: {
                    Image(systemName: "scalemass")
                }
                .accessibilityIdentifier("dayDetail.weighIn")
            }
            if let activeEnergyKcal {
                Label {
                    Text("Énergie active (Santé) : \(NutritionFormat.kcal(activeEnergyKcal)) kcal", comment: "Énergie active lue dans Santé, à titre d'information (RG40).")
                } icon: {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.statusDanger)
                }
                .accessibilityIdentifier("dayDetail.activeEnergy")
            }
        }
        .font(AppFont.subheadline)
        .foregroundStyle(.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .card()
    }
}

#if DEBUG
#Preview("Day detail, light") {
    NavigationStack {
        DayDetailView(date: LocalDate(Date(), in: .current).adding(days: -2))
    }
    .environment(SessionStore.preview())
}

#Preview("Day detail, dark") {
    NavigationStack {
        DayDetailView(date: LocalDate(Date(), in: .current))
    }
    .environment(SessionStore.preview())
    .preferredColorScheme(.dark)
}
#endif
