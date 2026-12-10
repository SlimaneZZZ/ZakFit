import Foundation
import Observation

// Carte Calories : consommé face à la cible du jour (RG52). « Restantes » = cible − consommé, sans les kcal brûlées.
struct CalorieSummary: Equatable {
    let consumedKcal: Decimal
    // nil sans objectif : anneau à 0, pas de « Restantes ».
    let targetKcal: Int?
    // −balanceKcal tant que l'objectif n'est pas dépassé.
    let remainingKcal: Decimal?
    // balanceKcal au-delà de l'objectif (U11).
    let excessKcal: Decimal?
    let burned: DashboardBurned
    let activeEnergyKcal: Decimal?

    // Anneau borné à 0…1 par ProgressRing : un dépassement le remplit.
    var progress: Double {
        guard let targetKcal, targetKcal > 0 else { return 0 }
        return DashboardFormat.double(consumedKcal) / Double(targetKcal)
    }
}

// Une carte d'alerte ou de conseil (décision D1), dans l'ordre de l'écran.
struct InsightCard: Identifiable {
    enum Style: Equatable {
        case danger
        case warning
        case advice
    }

    let id: Int
    let style: Style
    let text: LocalizedStringResource
}

// Une barre de la carte « Activité de la semaine » (décision D2), avec sa suggestion.
struct ActivityGoalLine: Identifiable {
    let goal: DashboardActivityGoal
    let title: String
    let suggestion: LocalizedStringResource?

    var id: UUID { goal.id }

    // Reste à faire, en unité de la métrique ; nil une fois l'objectif atteint.
    var remaining: Decimal? {
        guard !goal.reached else { return nil }
        let rest = Decimal(goal.targetValue) - goal.achievedValue
        return rest > 0 ? rest : nil
    }

    // Barre bornée à 100 %.
    var fraction: Double {
        min(max(DashboardFormat.double(goal.percent) / 100, 0), 1)
    }
}

// Onglet Aujourd'hui (UC23, US21). Rechargé à chaque apparition de l'onglet et après un repas ajouté par le « + » :
// le contenu affiché reste en place pendant le rechargement, et après un échec (bandeau d'erreur).
@MainActor
@Observable
final class DashboardViewModel {
    private(set) var dashboard: Dashboard?
    private(set) var error: AppError?
    // Référentiel des activités : nom du type suggéré et nom de la catégorie d'un objectif.
    private(set) var categories: [ActivityCategory] = []

    private let service: DashboardService
    private let activityService: ActivityService
    private let mealService: MealService
    private let foodService: FoodService
    private let session: SessionStore

    init(
        service: DashboardService,
        activityService: ActivityService,
        mealService: MealService,
        foodService: FoodService,
        session: SessionStore
    ) {
        self.service = service
        self.activityService = activityService
        self.mealService = mealService
        self.foodService = foodService
        self.session = session
    }

    // Le jour du profil à cet instant (RG38).
    var today: LocalDate { LocalDate(Date(), in: session.profileTimeZone) }

    // Jour du tableau affiché : celui de la réponse, aujourd'hui avant la première.
    var displayedDate: LocalDate { dashboard?.date ?? today }

    func load() async {
        do {
            // Sans date : l'API prend aujourd'hui dans le fuseau du profil, jamais un jour futur.
            let result = try await service.dashboard(on: nil)
            if needsCategories(result), categories.isEmpty {
                // Sans référentiel, la suggestion dit « d'activité » : l'échec n'empêche pas l'affichage.
                categories = (try? await activityService.categories()) ?? []
            }
            dashboard = result
            error = nil
        } catch let error as AppError {
            if !session.handle(error) {
                self.error = error
            }
        } catch {
            // Tâche annulée (onglet quitté) : le chargement suivant prend le relais.
        }
    }

    // « + » : l'éditeur d'un nouveau repas d'aujourd'hui, du type de l'heure, comme l'onglet Repas.
    func makeMealEditor() -> MealEditorViewModel {
        MealEditorViewModel(
            mealType: .suggested(in: session.profileTimeZone),
            eatenOn: today,
            mealService: mealService,
            foodService: foodService,
            session: session,
            offersPhoto: true
        )
    }

    // MARK: - Présentation

    var calorieSummary: CalorieSummary? {
        guard let dashboard else { return nil }
        let balance = dashboard.calorieTarget == nil ? nil : dashboard.balanceKcal
        return CalorieSummary(
            consumedKcal: dashboard.consumed.kcal,
            targetKcal: dashboard.calorieTarget?.kcal,
            remainingKcal: balance.flatMap { $0 <= 0 ? -$0 : nil },
            excessKcal: balance.flatMap { $0 > 0 ? $0 : nil },
            burned: dashboard.burned,
            activeEnergyKcal: dashboard.activeEnergyKcal
        )
    }

    // Les alertes d'abord, puis les macros manquantes, puis une suggestion sans objectif affiché (cas de secours).
    var insightCards: [InsightCard] {
        guard let dashboard else { return [] }
        var cards: [InsightCard] = []
        for alert in dashboard.alerts {
            let style: InsightCard.Style = if case .calorieGoalExceeded = alert { .danger } else { .warning }
            cards.append(InsightCard(id: cards.count, style: style, text: DashboardText.alert(alert)))
        }
        let goalIDs = Set(dashboard.activityGoals.map(\.id))
        for recommendation in dashboard.recommendations {
            switch recommendation {
            case .macroMissing(let macro, let grams):
                cards.append(InsightCard(id: cards.count, style: .advice, text: DashboardText.missing(macro, grams: grams)))
            case .activitySuggestion(let goalID, let typeID, let minutes, let kcal):
                guard !goalIDs.contains(goalID) else { continue }
                let text = DashboardText.activitySuggestion(minutes: minutes, activityName: typeName(typeID), kcal: kcal)
                cards.append(InsightCard(id: cards.count, style: .advice, text: text))
            }
        }
        return cards
    }

    var activityGoalLines: [ActivityGoalLine] {
        guard let dashboard else { return [] }
        return dashboard.activityGoals.map { goal in
            let suggestion = dashboard.recommendations.lazy.compactMap { recommendation -> LocalizedStringResource? in
                guard case .activitySuggestion(let goalID, let typeID, let minutes, let kcal) = recommendation,
                      goalID == goal.id else { return nil }
                return DashboardText.activitySuggestion(minutes: minutes, activityName: self.typeName(typeID), kcal: kcal)
            }.first
            return ActivityGoalLine(goal: goal, title: title(of: goal), suggestion: suggestion)
        }
    }

    // « Activité de la semaine » quand tous les objectifs sont hebdomadaires, comme dans Figma.
    var activityGoalsAreWeekly: Bool {
        activityGoalLines.allSatisfy { $0.goal.period == .week }
    }

    private func typeName(_ id: UUID) -> String? {
        categories.type(id: id)?.name.localized
    }

    // « Minutes actives par semaine · Cardio », comme l'onglet Objectifs.
    private func title(of goal: DashboardActivityGoal) -> String {
        let categoryName = goal.categoryID.flatMap { categories.category(id: $0)?.name.localized }
        let asGoal = ActivityGoal(
            id: goal.id, metric: goal.metric, period: goal.period, categoryID: goal.categoryID,
            categoryCode: nil, targetValue: goal.targetValue, validFrom: goal.periodStart, validTo: nil
        )
        return ActivityGoalFormat.title(asGoal, categoryName: categoryName)
    }

    private func needsCategories(_ dashboard: Dashboard) -> Bool {
        dashboard.activityGoals.contains { $0.categoryID != nil }
            || dashboard.recommendations.contains { if case .activitySuggestion = $0 { true } else { false } }
    }
}
