import Foundation
import Observation

// Nom d'un favori saisi dans une alerte (US14) : création depuis le menu d'un repas, ou renommage.
// Un 409 « nom déjà pris » reste affiché dans l'alerte, avec la saisie gardée.
@MainActor
@Observable
final class FavoriteNameEditor: Identifiable {
    enum Purpose: Equatable, Sendable {
        // « Enregistrer comme favori » : les lignes du repas, sans celles d'aliments archivés.
        case create(lines: [MealLineInput])
        case rename(favoriteID: UUID)
    }

    let purpose: Purpose
    var name: String
    private(set) var errorMessage: LocalizedStringResource?
    private(set) var isSaving = false

    @ObservationIgnored private let repository: any FavoriteMealRepository
    @ObservationIgnored private let session: SessionStore

    init(purpose: Purpose, name: String, repository: any FavoriteMealRepository, session: SessionStore) {
        self.purpose = purpose
        self.name = name
        self.repository = repository
        self.session = session
        if case .create(let lines) = purpose, lines.isEmpty {
            errorMessage = LocalizedStringResource(
                "Les aliments de ce repas sont archivés : il ne peut pas devenir un favori.",
                comment: "Enregistrer comme favori : toutes les lignes portent un aliment archivé (RG22)."
            )
        }
    }

    // « Enregistrer comme favori » depuis le menu d'un repas : nom prérempli « <Type> du <JJ/MM> » (décision Q10).
    // Les lignes d'aliments archivés sont retirées : l'API refuserait le favori (409).
    convenience init(meal: Meal, repository: any FavoriteMealRepository, session: SessionStore, locale: Locale = .autoupdatingCurrent) {
        let lines = meal.lines
            .filter { !$0.foodIsArchived }
            .map { MealLineInput(id: nil, foodID: $0.foodID, quantity: $0.quantity) }
        self.init(
            purpose: .create(lines: lines),
            name: Self.defaultName(for: meal, locale: locale),
            repository: repository,
            session: session
        )
    }

    // « Déjeuner du 08/12 » (« Lunch on 12/08 » en anglais, l'ordre du jour et du mois suit la région).
    static func defaultName(for meal: Meal, locale: Locale = .autoupdatingCurrent) -> String {
        let type = String(localized: meal.mealType.title)
        var style = Date.FormatStyle(date: .omitted, time: .omitted).day(.twoDigits).month(.twoDigits).locale(locale)
        style.timeZone = .current
        let day = meal.eatenOn.noon(in: .current).formatted(style)
        return String(localized: "\(type) du \(day)", comment: "Nom proposé pour un favori : type du repas et jour (JJ/MM).")
    }

    var isCreating: Bool {
        if case .create = purpose { return true }
        return false
    }

    var hasLines: Bool {
        if case .create(let lines) = purpose { return !lines.isEmpty }
        return true
    }

    var canSave: Bool { !isSaving && hasLines && FavoriteMealName.isValid(name) }

    // Enregistre le favori, ou le renomme. nil si l'envoi est refusé : le message s'affiche, la saisie reste.
    func save() async -> FavoriteMeal? {
        guard hasLines else { return nil }
        guard FavoriteMealName.isValid(name) else {
            errorMessage = LocalizedStringResource(
                "Le nom d'un favori compte de 1 à 80 caractères.",
                comment: "Nom d'un favori vide ou trop long (RG27)."
            )
            return nil
        }
        guard !isSaving else { return nil }
        isSaving = true
        defer { isSaving = false }
        errorMessage = nil
        let generation = session.generation
        do {
            let favorite: FavoriteMeal
            switch purpose {
            case .create(let lines):
                favorite = try await repository.createFavorite(name: name, lines: lines)
            case .rename(let id):
                favorite = try await repository.renameFavorite(id: id, to: name)
            }
            guard generation == session.generation else { return nil }
            return favorite
        } catch let error as AppError {
            guard generation == session.generation else { return nil }
            if !session.handle(error, from: generation) {
                errorMessage = error.message
            }
            return nil
        } catch {
            return nil
        }
    }
}

// Écran « Partir d'un favori » (UC15, Figma Favorite meals 40:1213) : la liste des favoris triée par nom, avec leurs
// totaux ; choisir un favori ouvre l'éditeur prérempli (valeurs actuelles, RG27) ; renommer et supprimer un favori.
@MainActor
@Observable
final class FavoriteMealsViewModel: Identifiable {
    private(set) var state: LoadState<[FavoriteMeal]> = .idle
    // Favori en cours de lecture (pour l'éditeur) ou de suppression : sa ligne est désactivée.
    private(set) var busyFavoriteID: UUID?
    // Échec d'une action (ouverture, suppression) : la liste reste en place, le bandeau l'explique.
    private(set) var actionError: AppError?

    @ObservationIgnored private let repository: any FavoriteMealRepository
    @ObservationIgnored private let mealRepository: any MealRepository
    @ObservationIgnored private let foodRepository: any FoodRepository
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let mealType: MealType
    @ObservationIgnored private let eatenOn: LocalDate
    @ObservationIgnored private let onMealSaved: @MainActor (Meal) async -> Void
    @ObservationIgnored private var loadNumber = 0

    init(
        repository: any FavoriteMealRepository,
        mealRepository: any MealRepository,
        foodRepository: any FoodRepository,
        clock: any Clock,
        session: SessionStore,
        mealType: MealType,
        eatenOn: LocalDate,
        onMealSaved: @escaping @MainActor (Meal) async -> Void = { _ in }
    ) {
        self.repository = repository
        self.mealRepository = mealRepository
        self.foodRepository = foodRepository
        self.clock = clock
        self.session = session
        self.mealType = mealType
        self.eatenOn = eatenOn
        self.onMealSaved = onMealSaved
    }

    var favorites: [FavoriteMeal] {
        guard case .loaded(let favorites) = state else { return [] }
        return favorites
    }

    // Liste triée par nom par l'API. Un rechargement garde la liste affichée jusqu'à la réponse.
    func load() async {
        loadNumber += 1
        let number = loadNumber
        if case .loaded = state {} else { state = .loading }
        let generation = session.generation
        do {
            let favorites = try await repository.favorites()
            guard number == loadNumber, generation == session.generation else { return }
            state = .loaded(favorites)
        } catch let error as AppError {
            guard number == loadNumber, generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                state = .failed(error)
            }
        } catch {
            // Tâche annulée : écran fermé.
        }
    }

    // Lit le favori (lignes aux valeurs actuelles) puis prépare l'éditeur d'un nouveau repas, `origin = favorite`.
    func openEditor(for favorite: FavoriteMeal) async -> MealEditorViewModel? {
        guard busyFavoriteID == nil else { return nil }
        busyFavoriteID = favorite.id
        defer { busyFavoriteID = nil }
        actionError = nil
        let generation = session.generation
        do {
            let current = try await repository.favorite(id: favorite.id)
            // Feuille fermée pendant la lecture (tâche annulée) : aucun éditeur ne doit s'ouvrir plus tard.
            guard generation == session.generation, !Task.isCancelled else { return nil }
            return MealEditorViewModel(
                favorite: current,
                mealType: mealType,
                eatenOn: eatenOn,
                mealRepository: mealRepository,
                foodRepository: foodRepository,
                clock: clock,
                session: session,
                onSaved: onMealSaved
            )
        } catch let error as AppError {
            guard generation == session.generation else { return nil }
            if !session.handle(error, from: generation) {
                actionError = error
            }
            return nil
        } catch {
            return nil
        }
    }

    func makeRenameEditor(for favorite: FavoriteMeal) -> FavoriteNameEditor {
        actionError = nil
        return FavoriteNameEditor(purpose: .rename(favoriteID: favorite.id), name: favorite.name, repository: repository, session: session)
    }

    // Suppression réelle, après la confirmation de l'écran, puis rechargement de la liste.
    @discardableResult
    func delete(_ favorite: FavoriteMeal) async -> Bool {
        guard busyFavoriteID == nil else { return false }
        busyFavoriteID = favorite.id
        defer { busyFavoriteID = nil }
        actionError = nil
        let generation = session.generation
        do {
            try await repository.deleteFavorite(id: favorite.id)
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
}
