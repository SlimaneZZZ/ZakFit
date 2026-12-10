import Foundation
import Observation

// Pastilles de la recherche (décision Q5) : « Tous » ou « Mes aliments » (onlyCustom).
// « Récents » et « Base CIQUAL » de Figma n'ont pas de paramètre dans l'API : écart noté.
enum FoodSearchFilter: CaseIterable, Identifiable {
    case all
    case mine

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .all: LocalizedStringResource("Tous", comment: "Pastille de la recherche : tous les aliments.")
        case .mine: LocalizedStringResource("Mes aliments", comment: "Pastille de la recherche : seulement les aliments personnalisés.")
        }
    }
}

// Ce qui empêche de chercher : moins de 2 caractères, ou plus de 100 (comme l'API, après les espaces retirés).
enum FoodSearchTextProblem: Equatable {
    case tooShort
    case tooLong
}

// Pourquoi la liste est vide (relecture m2) : sans texte, « Mes aliments » peut être vide parce que tous les aliments
// personnels sont masqués comme incompatibles (RG21) ; la vue ne doit pas dire alors qu'il n'y en a aucun.
enum FoodSearchEmptyState: Equatable {
    // Aucun résultat pour ce texte.
    case noResult(text: String)
    // « Mes aliments » sans texte : aucun aliment personnel, même parmi les incompatibles.
    case noCustomFood
    // « Mes aliments » sans texte : tous masqués, au nombre connu.
    case customFoodsHidden(count: Int)
    // « Mes aliments » sans texte : rien d'affiché, mais le compte des masqués n'a pas pu être lu.
    case customFoodsMaybeHidden
}

// Recherche d'un aliment pour l'éditeur (UC12) : texte (2 à 100 caractères), pastilles, interrupteur des
// incompatibles (RG21, masqués par défaut), nombre de masqués, pages au défilement. La vue lance la recherche
// avec `.task(id: viewModel.currentQuery)` après une courte attente : SwiftUI annule la précédente.
@MainActor
@Observable
final class FoodSearchViewModel {
    // Bornes du texte cherché, comme l'API (après les espaces retirés).
    static let minimumLength = 2
    static let maximumLength = 100

    var text = ""
    var filter: FoodSearchFilter = .all
    // Interrupteur « Afficher les incompatibles » (RG21) : éteint par défaut.
    var includeIncompatible = false

    // Résultats déjà chargés, toutes pages confondues.
    private(set) var state: LoadState<[FoodSummary]> = .idle
    private(set) var hasMore = false
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: AppError?
    // Aliments incompatibles avec le profil pour ce texte et cette pastille (masqués si l'interrupteur est éteint).
    // nil tant que le compte n'est pas connu (chargement, échec du 2e appel).
    private(set) var incompatibleCount: Int?

    private let service: FoodService
    private let session: SessionStore
    private let language: FoodSearchLanguage
    let pageSize: Int
    // Requête (page 1) des résultats affichés, et dernière page chargée.
    private var shownQuery: FoodSearchQuery?
    private var loadedPage = 0
    // Texte gardé pendant qu'une fiche ou le formulaire est ouvert : iOS vide le champ derrière.
    private var keptText: String?

    init(service: FoodService, session: SessionStore, language: FoodSearchLanguage = .app, pageSize: Int = 20) {
        self.service = service
        self.session = session
        self.language = language
        self.pageSize = pageSize
    }

    // Texte réellement cherché : sans espaces autour.
    var searchedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Rien à signaler pour un champ vide ; sinon le texte doit compter de 2 à 100 caractères.
    var textProblem: FoodSearchTextProblem? {
        let count = searchedText.count
        if count == 0 { return nil }
        if count < Self.minimumLength { return .tooShort }
        if count > Self.maximumLength { return .tooLong }
        return nil
    }

    var isTextValid: Bool { (Self.minimumLength...Self.maximumLength).contains(searchedText.count) }

    // « Mes aliments » sans texte : la liste complète des aliments personnalisés, triée par nom (l'API accepte
    // `onlyCustom` sans `search`). Un aliment dont on a oublié le nom se retrouve, et se supprime.
    var listsAllCustomFoods: Bool { filter == .mine && searchedText.isEmpty }

    // Une recherche peut partir : texte de 2 à 100 caractères, ou « Mes aliments » sans texte.
    var canSearch: Bool { isTextValid || listsAllCustomFoods }

    // Recherche à faire pour le texte, la pastille et l'interrupteur actuels ; nil s'il n'y a rien à chercher.
    var currentQuery: FoodSearchQuery? {
        canSearch ? query(for: searchedText) : nil
    }

    // Liste chargée et vide : ce que la vue doit dire. nil si la liste n'est pas chargée ou pas vide.
    var emptyState: FoodSearchEmptyState? {
        guard case .loaded(let foods) = state, foods.isEmpty else { return nil }
        guard searchedText.isEmpty else { return .noResult(text: searchedText) }
        if includeIncompatible { return .noCustomFood }
        guard let incompatibleCount else { return .customFoodsMaybeHidden }
        return incompatibleCount > 0 ? .customFoodsHidden(count: incompatibleCount) : .noCustomFood
    }

    // Requête de la page 1 pour un texte, avec la pastille et l'interrupteur, triée dans la langue de l'app.
    func query(for text: String) -> FoodSearchQuery {
        FoodSearchQuery(
            text: text.isEmpty ? nil : text,
            includeIncompatible: includeIncompatible,
            onlyCustom: filter == .mine,
            language: language,
            page: 1,
            per: pageSize
        )
    }

    // 2e appel du compte des masqués : même recherche, interrupteur inverse, un seul résultat (seul `total` sert).
    static func countQuery(for query: FoodSearchQuery) -> FoodSearchQuery {
        var count = query
        count.includeIncompatible.toggle()
        count.page = 1
        count.per = 1
        return count
    }

    // Avant d'ouvrir une fiche ou le formulaire : fermer la recherche active vide le champ (iOS). Le texte est gardé
    // pour être remis au retour.
    func keepTextBeforeLeaving() {
        keptText = text
    }

    // Au retour sur la recherche : le texte gardé revient. `.task(id:)` relance alors la recherche,
    // qui ne repart que si les résultats affichés ne sont plus ceux de ce texte.
    func restoreKeptText() {
        guard let kept = keptText else { return }
        text = kept
        keptText = nil
    }

    // « Rechercher » du clavier, ou retour après la suppression d'un aliment : la recherche repart sans attendre.
    func searchNow() async {
        shownQuery = nil
        await search()
    }

    // Page 1 et compte des masqués, en parallèle. Le compte est un plus : son échec ne cache pas les résultats.
    func search() async {
        // Texte gardé : le champ est vide derrière une fiche, rien ne part.
        guard keptText == nil else { return }
        // Résultats déjà affichés pour cette recherche (retour d'une fiche) : rien à refaire.
        if let shownQuery, shownQuery == currentQuery { return }
        reset()
        guard let query = currentQuery else { return }
        state = .loading
        async let counted = service.searchFoods(Self.countQuery(for: query))
        do {
            let page = try await service.searchFoods(query)
            // Le compte est attendu avant d'afficher la liste : une liste vide ne dit pas un instant
            // « aucun aliment à toi » quand tout est masqué.
            let other = try? await counted
            state = .loaded(page.items)
            hasMore = page.hasMore
            shownQuery = query
            loadedPage = 1
            guard let other else { return }
            let withIncompatible = query.includeIncompatible ? page.total : other.total
            let withoutIncompatible = query.includeIncompatible ? other.total : page.total
            incompatibleCount = max(0, withIncompatible - withoutIncompatible)
        } catch let error as AppError {
            if !session.handle(error) {
                state = .failed(error)
            }
        } catch {
            // Tâche annulée par `.task(id:)` : la recherche suivante prend le relais.
        }
    }

    private func reset() {
        state = .idle
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        incompatibleCount = nil
        shownQuery = nil
        loadedPage = 0
    }

    // Appelé quand une ligne apparaît : la dernière ligne affichée charge la page suivante.
    func loadMoreIfNeeded(after food: FoodSummary) async {
        guard case .loaded(let foods) = state, foods.last?.id == food.id, loadMoreError == nil else { return }
        await loadMore()
    }

    // Page suivante des mêmes résultats, ajoutée à la fin (sans doublon).
    func loadMore() async {
        guard hasMore, !isLoadingMore, let base = shownQuery else { return }
        var next = base
        next.page = loadedPage + 1
        isLoadingMore = true
        defer { isLoadingMore = false }
        loadMoreError = nil
        do {
            let page = try await service.searchFoods(next)
            // Une autre recherche a remplacé la liste pendant le chargement : cette page ne lui va pas.
            guard shownQuery == base, case .loaded(let foods) = state else { return }
            let known = Set(foods.map(\.id))
            state = .loaded(foods + page.items.filter { !known.contains($0.id) })
            loadedPage = next.page
            hasMore = page.hasMore && !page.items.isEmpty
        } catch let error as AppError {
            if !session.handle(error) {
                loadMoreError = error
            }
        } catch {}
    }

    // « Réessayer » sous les résultats, après l'échec d'une page.
    func retryLoadMore() async {
        loadMoreError = nil
        await loadMore()
    }
}

// Identité de l'objet : la recherche poussée dans la pile de l'éditeur.
extension FoodSearchViewModel: Hashable {
    nonisolated static func == (lhs: FoodSearchViewModel, rhs: FoodSearchViewModel) -> Bool {
        lhs === rhs
    }

    nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}

extension FoodSearchLanguage {
    // Langue d'affichage de l'app (fr ou en), qui sert au tri des résultats.
    static var app: FoodSearchLanguage {
        Bundle.main.preferredLocalizations.first == "en" ? .en : .fr
    }
}
