import Foundation
import Observation

extension MealType {
    // Type du repas à l'heure actuelle dans le fuseau donné : sert au « + » de Repas et d'Aujourd'hui.
    static func suggested(in timeZone: TimeZone) -> MealType {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        switch calendar.component(.hour, from: Date()) {
        case ..<11: return .breakfast
        case ..<15: return .lunch
        case ..<18: return .snack
        default: return .dinner
        }
    }
}

// Une place de l'écran Repas : un type de repas et ses repas du jour, dans l'ordre de la journée.
// Sans repas, la place devient la carte vide « Rien pour l'instant ».
struct MealSection: Equatable, Identifiable {
    let mealType: MealType
    let meals: [Meal]

    var id: MealType { mealType }
}

// Bandeau du jour : « X / cible kcal », ou « X kcal » sans objectif calorique.
struct DaySummary: Equatable {
    // Somme des repas, calculée par l'API (RG26).
    let consumedKcal: Decimal
    // Cible du jour affiché (RG52), nil sans objectif.
    let targetKcal: Int?
}

// Écran Repas (UC18) : la journée affichée, ses repas groupés par type et le total face à la cible.
// « Aujourd'hui » se calcule dans le fuseau du profil, et aucun jour futur n'est jamais demandé.
@MainActor
@Observable
final class MealsViewModel {
    private(set) var day: LocalDate
    private(set) var state: LoadState<MealDay> = .idle
    // Échec d'une action sur un repas (suppression) : l'écran reste en place, le bandeau l'explique.
    private(set) var actionError: AppError?
    // Repas en cours de suppression : son menu est désactivé.
    private(set) var deletingMealID: UUID?

    private let mealService: MealService
    private let foodService: FoodService
    private let favoriteService: FavoriteMealService
    private let session: SessionStore
    // Dernier « aujourd'hui » vu au chargement : l'écran qui le montrait suit le jour suivant (relecture logique, I2).
    private var knownToday: LocalDate
    // Éditeur montré en feuille, gardé jusqu'à sa fermeture.
    private var openedEditor: MealEditorViewModel?

    init(
        mealService: MealService,
        foodService: FoodService,
        favoriteService: FavoriteMealService,
        session: SessionStore
    ) {
        self.mealService = mealService
        self.foodService = foodService
        self.favoriteService = favoriteService
        self.session = session
        let today = LocalDate(Date(), in: session.profileTimeZone)
        day = today
        knownToday = today
    }

    // Le jour du profil à cet instant (RG38).
    var today: LocalDate { LocalDate(Date(), in: session.profileTimeZone) }

    var isShowingToday: Bool { day >= today }

    // Le jour suivant n'est proposé que pour un jour passé.
    var canShowNextDay: Bool { day < today }

    var sections: [MealSection] {
        guard case .loaded(let mealDay) = state else { return [] }
        return MealType.allCases.map { type in
            MealSection(mealType: type, meals: mealDay.meals.filter { $0.mealType == type })
        }
    }

    // Ordre de Figma (Meals 23:123) : les repas du jour dans l'ordre de la journée, puis les cartes vides.
    var displayedSections: [MealSection] {
        let sections = sections
        return sections.filter { !$0.meals.isEmpty } + sections.filter(\.meals.isEmpty)
    }

    var summary: DaySummary? {
        guard case .loaded(let mealDay) = state else { return nil }
        return DaySummary(consumedKcal: mealDay.consumed.kcal, targetKcal: mealDay.calorieTarget?.kcal)
    }

    func showPreviousDay() {
        day = day.adding(days: -1)
    }

    func showNextDay() {
        guard canShowNextDay else { return }
        day = day.adding(days: 1)
    }

    // Charge le jour affiché. Un rechargement du même jour garde l'écran en place jusqu'à la réponse.
    func load() async {
        let today = self.today
        // Minuit passé pendant que l'écran montrait aujourd'hui : il passe au nouveau jour, et le « + » avec lui.
        if day == knownToday, today > knownToday { day = today }
        knownToday = today
        // Fuseau changé ou minuit passé à l'envers : on revient à aujourd'hui plutôt que de lire le futur.
        if day > today { day = today }
        let requested = day
        if case .loaded(let current) = state, current.date == requested {
            // Même jour : le contenu reste affiché pendant le rechargement.
        } else {
            state = .loading
        }
        do {
            let result = try await mealService.day(requested)
            state = .loaded(result)
        } catch let error as AppError {
            if !session.handle(error) {
                state = .failed(error)
            }
        } catch {
            // Tâche annulée (changement de jour) : le chargement suivant prend le relais.
        }
    }

    // Type proposé par le bouton « + » : celui de l'heure du profil, aujourd'hui ; le petit-déjeuner pour un jour passé.
    var suggestedMealType: MealType {
        isShowingToday ? .suggested(in: session.profileTimeZone) : .breakfast
    }

    // Éditeur d'un nouveau repas, pour le jour affiché.
    func makeEditor(mealType: MealType? = nil) -> MealEditorViewModel {
        open(MealEditorViewModel(
            mealType: mealType ?? suggestedMealType,
            eatenOn: day,
            mealService: mealService,
            foodService: foodService,
            session: session,
            offersPhoto: true
        ))
    }

    // Éditeur d'un repas enregistré (menu « Modifier ») : PUT.
    func makeEditor(for meal: Meal) -> MealEditorViewModel {
        open(MealEditorViewModel(meal: meal, mealService: mealService, foodService: foodService, session: session))
    }

    // « Partir d'un favori » (menu du « + », décision Q4) : un nouveau repas pour le jour affiché.
    func makeFavorites() -> FavoriteMealsViewModel {
        FavoriteMealsViewModel(
            service: favoriteService,
            mealService: mealService,
            foodService: foodService,
            session: session,
            mealType: suggestedMealType,
            eatenOn: day
        )
    }

    // Retient l'éditeur montré en feuille : à sa fermeture, `editorClosed` lit le repas enregistré.
    func open(_ editor: MealEditorViewModel) -> MealEditorViewModel {
        openedEditor = editor
        return editor
    }

    // « Enregistrer comme favori » (menu d'un repas, décision Q10) : alerte de nom préremplie.
    func makeFavoriteNameEditor(for meal: Meal) -> FavoriteNameEditor {
        actionError = nil
        return FavoriteNameEditor(meal: meal, service: favoriteService, session: session)
    }

    // Suppression réelle d'un repas, après la confirmation de l'écran (US16), puis rechargement du jour.
    @discardableResult
    func delete(_ meal: Meal) async -> Bool {
        guard deletingMealID == nil else { return false }
        deletingMealID = meal.id
        defer { deletingMealID = nil }
        actionError = nil
        do {
            try await mealService.deleteMeal(id: meal.id)
            await load()
            return true
        } catch let error as AppError {
            if !session.handle(error) {
                actionError = error
            }
            return false
        } catch {
            return false
        }
    }

    func clearActionError() {
        actionError = nil
    }

    // Feuille de l'éditeur fermée. Le repas enregistré peut être d'un autre jour (choisi dans l'éditeur) :
    // l'écran montre son jour. Puis la journée est relue.
    func editorClosed() async {
        if let meal = openedEditor?.savedMeal {
            day = min(meal.eatenOn, today)
        }
        openedEditor = nil
        await load()
    }
}
