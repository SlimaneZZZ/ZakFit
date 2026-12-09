import Foundation
import Observation

// Pastilles de la recherche (décision Q5) : « Tous » ou « Mes aliments » (onlyCustom).
// « Récents » et « Base CIQUAL » de Figma n'ont pas de paramètre dans l'API : écart noté.
enum FoodSearchFilter: CaseIterable, Identifiable, Sendable {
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
enum FoodSearchTextProblem: Equatable, Sendable {
    case tooShort
    case tooLong
}

// Pourquoi la liste est vide (relecture m2) : sans texte, « Mes aliments » peut être vide parce que tous les aliments
// personnels sont masqués comme incompatibles (RG21) ; la vue ne doit pas dire alors qu'il n'y en a aucun.
enum FoodSearchEmptyState: Equatable, Sendable {
    // Aucun résultat pour ce texte.
    case noResult(text: String)
    // « Mes aliments » sans texte : aucun aliment personnel, même parmi les incompatibles.
    case noCustomFood
    // « Mes aliments » sans texte : tous masqués, au nombre connu.
    case customFoodsHidden(count: Int)
    // « Mes aliments » sans texte : rien d'affiché, mais le compte des masqués n'a pas pu être lu.
    case customFoodsMaybeHidden
}

// Recherche d'un aliment pour l'éditeur (UC12) : texte (2 à 100 caractères, courte attente, annulation de la
// recherche précédente), pastilles, interrupteur des incompatibles (RG21, masqués par défaut), nombre de masqués,
// pages au défilement.
@MainActor
@Observable
final class FoodSearchViewModel {
    // Bornes du texte cherché, comme l'API (après les espaces retirés).
    static let minimumLength = 2
    static let maximumLength = 100

    // Texte du champ. Chaque changement relance la recherche après une courte attente.
    var text = "" {
        didSet {
            guard text != oldValue else { return }
            scheduleSearch()
        }
    }

    // Pastille choisie : la recherche repart tout de suite, sans attente.
    var filter: FoodSearchFilter = .all {
        didSet {
            guard filter != oldValue else { return }
            scheduleSearch(after: .zero)
        }
    }

    // Interrupteur « Afficher les incompatibles » (RG21) : éteint par défaut.
    var includeIncompatible = false {
        didSet {
            guard includeIncompatible != oldValue else { return }
            scheduleSearch(after: .zero)
        }
    }

    // Résultats déjà chargés, toutes pages confondues.
    private(set) var state: LoadState<[FoodSummary]> = .idle
    private(set) var hasMore = false
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: AppError?
    // Aliments incompatibles avec le profil pour ce texte et cette pastille (masqués si l'interrupteur est éteint).
    // nil tant que le compte n'est pas connu (chargement, échec du 2e appel).
    private(set) var incompatibleCount: Int?

    @ObservationIgnored private let repository: any FoodRepository
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let language: FoodSearchLanguage
    @ObservationIgnored let pageSize: Int
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var loadMoreTask: Task<Void, Never>?
    // Requête (page 1) des résultats affichés, et dernière page chargée.
    @ObservationIgnored private var shownQuery: FoodSearchQuery?
    @ObservationIgnored private var loadedPage = 0
    @ObservationIgnored private var keptText: String?
    // Une relance (« Rechercher », retour après une suppression) demandée pendant que le texte est gardé : elle part
    // au retour, une fois le texte remis.
    @ObservationIgnored private var refreshAfterRestore = false

    init(
        repository: any FoodRepository,
        session: SessionStore,
        debounce: Duration = .milliseconds(300),
        language: FoodSearchLanguage = .app,
        pageSize: Int = 20
    ) {
        self.repository = repository
        self.session = session
        self.debounce = debounce
        self.language = language
        self.pageSize = pageSize
    }

    // Texte réellement cherché : sans espaces autour.
    var searchedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isTextLongEnough: Bool { searchedText.count >= Self.minimumLength }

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

    // Annule la recherche en cours (et sa requête), puis en lance une autre après l'attente.
    func scheduleSearch() {
        scheduleSearch(after: debounce)
    }

    private func scheduleSearch(after delay: Duration) {
        // Texte gardé (fiche ou formulaire ouvert) : iOS vide le champ derrière, rien ne part ; les résultats restent
        // tels quels jusqu'au retour (relecture m3).
        guard keptText == nil else { return }
        searchTask?.cancel()
        loadMoreTask?.cancel()
        guard canSearch else {
            searchTask = nil
            reset()
            return
        }
        let text = searchedText
        searchTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled else { return }
            await self?.search(text)
        }
    }

    // Avant d'ouvrir une fiche ou le formulaire : fermer la recherche active vide le champ (iOS). Le texte est gardé
    // pour être remis au retour.
    func keepTextBeforeLeaving() {
        keptText = text
    }

    // Au retour sur la recherche : le texte gardé revient. La recherche repart tout de suite seulement si les résultats
    // affichés ne sont plus ceux de ce texte, ou si une relance a été demandée entre-temps (suppression).
    func restoreKeptText() {
        guard let kept = keptText else { return }
        text = kept
        keptText = nil
        let mustRefresh = refreshAfterRestore
        refreshAfterRestore = false
        guard mustRefresh || shownQuery != query(for: searchedText) else { return }
        scheduleSearch(after: .zero)
    }

    // « Rechercher » du clavier : sans attendre.
    func searchNow() async {
        guard keptText == nil else {
            refreshAfterRestore = true
            return
        }
        searchTask?.cancel()
        searchTask = nil
        guard canSearch else {
            reset()
            return
        }
        await search(searchedText)
    }

    // Attend la recherche programmée (tests, et fin d'une saisie).
    func waitForScheduledSearch() async {
        await searchTask?.value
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

    // Page 1 et compte des masqués, en parallèle. Le compte est un plus : son échec ne cache pas les résultats.
    func search(_ text: String) async {
        let query = query(for: text)
        loadMoreTask?.cancel()
        reset()
        state = .loading
        let generation = session.generation
        let repository = repository
        async let counted = repository.searchFoods(Self.countQuery(for: query))
        do {
            let page = try await repository.searchFoods(query)
            // Le texte, la pastille ou l'interrupteur a changé, ou la tâche a été annulée : cette réponse ne vaut plus.
            guard isCurrent(query, generation: generation) else { return }
            // Liste vide : le compte des masqués dit pourquoi (relecture m2). Il est attendu avant d'afficher la liste,
            // pour que la vue vide ne dise pas un instant « aucun aliment à toi » quand tout est masqué.
            var other: Page<FoodSummary>?
            let countFirst = page.items.isEmpty
            if countFirst {
                other = try? await counted
                guard isCurrent(query, generation: generation) else { return }
            }
            state = .loaded(page.items)
            hasMore = page.hasMore
            shownQuery = query
            loadedPage = 1
            if !countFirst {
                other = try? await counted
                guard isCurrent(query, generation: generation) else { return }
            }
            guard let other else { return }
            let withIncompatible = query.includeIncompatible ? page.total : other.total
            let withoutIncompatible = query.includeIncompatible ? other.total : page.total
            incompatibleCount = max(0, withIncompatible - withoutIncompatible)
        } catch let error as AppError {
            guard isCurrent(query, generation: generation) else { return }
            if !session.handle(error, from: generation) {
                state = .failed(error)
            }
        } catch {
            // Tâche annulée : la recherche suivante prend le relais.
        }
    }

    private func isCurrent(_ query: FoodSearchQuery, generation: SessionGeneration) -> Bool {
        !Task.isCancelled && self.query(for: searchedText) == query && generation == session.generation
    }

    // Appelé quand une ligne apparaît : la dernière ligne affichée charge la page suivante.
    func loadMoreIfNeeded(after food: FoodSummary) {
        guard case .loaded(let foods) = state, foods.last?.id == food.id, hasMore, !isLoadingMore, loadMoreError == nil else { return }
        loadMoreTask = Task { [weak self] in
            await self?.loadMore()
        }
    }

    // Page suivante des mêmes résultats, ajoutée à la fin (sans doublon).
    func loadMore() async {
        guard hasMore, !isLoadingMore, let base = shownQuery, case .loaded = state else { return }
        var next = base
        next.page = loadedPage + 1
        isLoadingMore = true
        loadMoreError = nil
        let generation = session.generation
        do {
            let page = try await repository.searchFoods(next)
            guard !Task.isCancelled, shownQuery == base, generation == session.generation,
                  case .loaded(let foods) = state else { return }
            let known = Set(foods.map(\.id))
            state = .loaded(foods + page.items.filter { !known.contains($0.id) })
            loadedPage = next.page
            hasMore = page.hasMore && !page.items.isEmpty
            isLoadingMore = false
        } catch let error as AppError {
            guard shownQuery == base, generation == session.generation else { return }
            isLoadingMore = false
            if !session.handle(error, from: generation) {
                loadMoreError = error
            }
        } catch {
            if shownQuery == base { isLoadingMore = false }
        }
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
