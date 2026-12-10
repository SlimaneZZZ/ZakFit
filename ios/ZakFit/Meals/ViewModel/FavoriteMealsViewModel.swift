import Foundation
import Observation

// Nom d'un favori saisi dans une alerte (US14) : création depuis le menu d'un repas, ou renommage.
// Un 409 « nom déjà pris » reste affiché dans l'alerte, avec la saisie gardée.
@MainActor
@Observable
final class FavoriteNameEditor: Identifiable {
    enum Purpose: Equatable {
        // « Enregistrer comme favori » : les lignes du repas, sans celles d'aliments archivés.
        case create(lines: [MealLineInput])
        case rename(favoriteID: UUID)
    }

    let purpose: Purpose
    var name: String
    private(set) var errorMessage: LocalizedStringResource?
    private(set) var isSaving = false

    private let service: FavoriteMealService
    private let session: SessionStore

    init(purpose: Purpose, name: String, service: FavoriteMealService, session: SessionStore) {
        self.purpose = purpose
        self.name = name
        self.service = service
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
    convenience init(meal: Meal, service: FavoriteMealService, session: SessionStore, locale: Locale = .autoupdatingCurrent) {
        let lines = meal.lines
            .filter { !$0.foodIsArchived }
            .map { MealLineInput(id: nil, foodID: $0.foodID, quantity: $0.quantity) }
        self.init(
            purpose: .create(lines: lines),
            name: Self.defaultName(for: meal, locale: locale),
            service: service,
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
        do {
            let favorite: FavoriteMeal
            switch purpose {
            case .create(let lines):
                favorite = try await service.createFavorite(name: name, lines: lines)
            case .rename(let id):
                favorite = try await service.renameFavorite(id: id, to: name)
            }
            return favorite
        } catch let error as AppError {
            if !session.handle(error) {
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

    private let service: FavoriteMealService
    private let mealService: MealService
    private let foodService: FoodService
    private let session: SessionStore
    private let mealType: MealType
    private let eatenOn: LocalDate

    init(
        service: FavoriteMealService,
        mealService: MealService,
        foodService: FoodService,
        session: SessionStore,
        mealType: MealType,
        eatenOn: LocalDate
    ) {
        self.service = service
        self.mealService = mealService
        self.foodService = foodService
        self.session = session
        self.mealType = mealType
        self.eatenOn = eatenOn
    }

    var favorites: [FavoriteMeal] {
        guard case .loaded(let favorites) = state else { return [] }
        return favorites
    }

    // Liste triée par nom par l'API. Un rechargement garde la liste affichée jusqu'à la réponse.
    func load() async {
        if case .loaded = state {} else { state = .loading }
        do {
            let favorites = try await service.favorites()
            state = .loaded(favorites)
        } catch let error as AppError {
            if !session.handle(error) {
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
        do {
            let current = try await service.favorite(id: favorite.id)
            return MealEditorViewModel(
                favorite: current,
                mealType: mealType,
                eatenOn: eatenOn,
                mealService: mealService,
                foodService: foodService,
                session: session
            )
        } catch let error as AppError {
            if !session.handle(error) {
                actionError = error
            }
            return nil
        } catch {
            return nil
        }
    }

    func makeRenameEditor(for favorite: FavoriteMeal) -> FavoriteNameEditor {
        actionError = nil
        return FavoriteNameEditor(purpose: .rename(favoriteID: favorite.id), name: favorite.name, service: service, session: session)
    }

    // Suppression réelle, après la confirmation de l'écran, puis rechargement de la liste.
    @discardableResult
    func delete(_ favorite: FavoriteMeal) async -> Bool {
        guard busyFavoriteID == nil else { return false }
        busyFavoriteID = favorite.id
        defer { busyFavoriteID = nil }
        actionError = nil
        do {
            try await service.deleteFavorite(id: favorite.id)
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
}
