import Foundation
import Observation

// Une place de l'écran Repas : un type de repas et ses repas du jour, dans l'ordre de la journée.
// Sans repas, la place devient la carte vide « Rien pour l'instant ».
struct MealSection: Equatable, Identifiable, Sendable {
    let mealType: MealType
    let meals: [Meal]

    var id: MealType { mealType }
}

// Bandeau du jour : « X / cible kcal », ou « X kcal » sans objectif calorique.
struct DaySummary: Equatable, Sendable {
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

    @ObservationIgnored private let dayRepository: any DayRepository
    @ObservationIgnored private let mealRepository: any MealRepository
    @ObservationIgnored private let foodRepository: any FoodRepository
    @ObservationIgnored private let favoriteRepository: any FavoriteMealRepository
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private let session: SessionStore
    // Analyse d'une photo pour un nouveau repas (UC16) ; nil : pas de bouton « Photo ».
    @ObservationIgnored private let photoAnalyzer: (any MealPhotoAnalyzing)?
    // Numéro du dernier chargement lancé : la réponse d'un chargement dépassé est ignorée.
    @ObservationIgnored private var loadNumber = 0
    // Dernier « aujourd'hui » vu au chargement : l'écran qui le montrait suit le jour suivant (relecture logique, I2).
    @ObservationIgnored private var knownToday: LocalDate

    init(
        dayRepository: any DayRepository,
        mealRepository: any MealRepository,
        foodRepository: any FoodRepository,
        favoriteRepository: any FavoriteMealRepository,
        clock: any Clock,
        session: SessionStore,
        photoAnalyzer: (any MealPhotoAnalyzing)? = nil
    ) {
        self.photoAnalyzer = photoAnalyzer
        self.dayRepository = dayRepository
        self.mealRepository = mealRepository
        self.foodRepository = foodRepository
        self.favoriteRepository = favoriteRepository
        self.clock = clock
        self.session = session
        let today = LocalDate(clock.now(), in: session.profileTimeZone)
        day = today
        knownToday = today
    }

    // Le jour du profil à cet instant (RG38).
    var today: LocalDate { LocalDate(clock.now(), in: session.profileTimeZone) }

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
        loadNumber += 1
        let number = loadNumber
        if case .loaded(let current) = state, current.date == requested {
            // Même jour : le contenu reste affiché pendant le rechargement.
        } else {
            state = .loading
        }
        // Lue avant la requête : la réponse d'une session close ne touche pas la suivante.
        let generation = session.generation
        do {
            let result = try await dayRepository.day(requested)
            guard number == loadNumber, generation == session.generation else { return }
            state = .loaded(result)
        } catch let error as AppError {
            guard number == loadNumber, generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                state = .failed(error)
            }
        } catch {
            // Tâche annulée (changement de jour) : le chargement suivant prend le relais.
        }
    }

    // Type proposé par le bouton « + » : celui de l'heure du profil, aujourd'hui ; le petit-déjeuner pour un jour passé.
    var suggestedMealType: MealType {
        guard isShowingToday else { return .breakfast }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = session.profileTimeZone
        switch calendar.component(.hour, from: clock.now()) {
        case ..<11: return .breakfast
        case ..<15: return .lunch
        case ..<18: return .snack
        default: return .dinner
        }
    }

    // Éditeur d'un nouveau repas, pour le jour affiché. Après l'enregistrement, la journée du repas est rechargée.
    func makeEditor(mealType: MealType? = nil) -> MealEditorViewModel {
        MealEditorViewModel(
            mealType: mealType ?? suggestedMealType,
            eatenOn: day,
            mealRepository: mealRepository,
            foodRepository: foodRepository,
            clock: clock,
            session: session,
            photoAnalyzer: photoAnalyzer,
            onSaved: { [weak self] meal in
                await self?.mealSaved(meal)
            }
        )
    }

    // Éditeur d'un repas enregistré (menu « Modifier ») : PUT, puis la journée du repas est rechargée.
    func makeEditor(for meal: Meal) -> MealEditorViewModel {
        MealEditorViewModel(
            meal: meal,
            mealRepository: mealRepository,
            foodRepository: foodRepository,
            clock: clock,
            session: session,
            onSaved: { [weak self] meal in
                await self?.mealSaved(meal)
            }
        )
    }

    // « Partir d'un favori » (menu du « + », décision Q4) : un nouveau repas pour le jour affiché.
    func makeFavorites() -> FavoriteMealsViewModel {
        FavoriteMealsViewModel(
            repository: favoriteRepository,
            mealRepository: mealRepository,
            foodRepository: foodRepository,
            clock: clock,
            session: session,
            mealType: suggestedMealType,
            eatenOn: day,
            onMealSaved: { [weak self] meal in
                await self?.mealSaved(meal)
            }
        )
    }

    // « Enregistrer comme favori » (menu d'un repas, décision Q10) : alerte de nom préremplie.
    func makeFavoriteNameEditor(for meal: Meal) -> FavoriteNameEditor {
        actionError = nil
        return FavoriteNameEditor(meal: meal, repository: favoriteRepository, session: session)
    }

    // Suppression réelle d'un repas, après la confirmation de l'écran (US16), puis rechargement du jour.
    @discardableResult
    func delete(_ meal: Meal) async -> Bool {
        guard deletingMealID == nil else { return false }
        deletingMealID = meal.id
        defer { deletingMealID = nil }
        actionError = nil
        let generation = session.generation
        do {
            try await mealRepository.deleteMeal(id: meal.id)
            guard generation == session.generation else { return false }
            await load()
            return true
        } catch let error as AppError {
            guard generation == session.generation else { return false }
            if !session.handle(error, from: generation) {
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

    // Le repas enregistré peut être d'un autre jour (choisi dans l'éditeur) : l'écran montre son jour.
    func mealSaved(_ meal: Meal) async {
        day = min(meal.eatenOn, today)
        await load()
    }
}
