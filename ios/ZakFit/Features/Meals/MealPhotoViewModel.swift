import CoreGraphics
import Foundation
import Observation
import Synchronization

// Une ligne de la proposition : un aliment vu sur la photo, ses grammes, et les aliments de la base trouvés pour son nom.
// Aucun aliment n'est présélectionné : l'utilisateur choisit, cherche un autre nom, ou retire la ligne.
struct MealPhotoLine: Equatable, Identifiable, Sendable {
    let id: UUID
    // Nom vu sur la photo (« poulet »), affiché tel quel.
    let seenName: String
    // Grammes estimés par l'analyse, bornés de 0 à 5 000 g comme l'API (RG28).
    let estimatedG: Decimal
    // Champ des grammes, prérempli avec l'estimation, modifiable.
    var gramsText: String
    // Champ de recherche de la ligne, prérempli avec le nom vu.
    var searchText: String
    // Texte de la dernière recherche : le nom vu, puis ce que l'utilisateur a cherché.
    var searchedText: String
    // Vrai dès que l'utilisateur a cherché lui-même un autre nom pour cette ligne.
    var isOwnSearch = false
    // Numéro de la dernière recherche de la ligne : la réponse d'une recherche plus ancienne est ignorée.
    var searchNumber = 0
    // Premiers résultats de la recherche d'aliments pour ce nom.
    var candidates: LoadState<[FoodSummary]> = .loading
    var chosenFoodID: UUID?

    init(id: UUID, seenName: String, estimatedG: Decimal, gramsText: String) {
        self.id = id
        self.seenName = seenName
        self.estimatedG = estimatedG
        self.gramsText = gramsText
        searchText = seenName
        searchedText = seenName
    }

    // Grammes du champ, arrondis à 2 décimales comme l'API. nil si le champ n'est pas un nombre.
    var grams: Decimal? {
        NutritionFormat.decimal(from: gramsText)?.rounded(scale: NutritionFormat.gramsFractionDigits)
    }

    @MainActor
    var hasValidGrams: Bool {
        grams.map { MealEditorViewModel.gramsRange.contains($0) } ?? false
    }

    var chosenFood: FoodSummary? {
        guard let chosenFoodID, case .loaded(let foods) = candidates else { return nil }
        return foods.first { $0.id == chosenFoodID }
    }

    // L'aliment choisi et des grammes valables : la ligne peut rejoindre le repas.
    @MainActor
    var choice: MealPhotoChoice? {
        guard let food = chosenFood, let grams, hasValidGrams else { return nil }
        return MealPhotoChoice(food: food, grams: grams, estimatedG: estimatedG)
    }

    // Texte du champ de recherche, s'il compte de 2 à 100 caractères comme la recherche de l'app.
    @MainActor
    var validSearchText: String? {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return (FoodSearchViewModel.minimumLength...FoodSearchViewModel.maximumLength).contains(text.count) ? text : nil
    }
}

// Feuille « Photo d'un plat » (UC16, US17, RG28) : choix de la photo, analyse annulable sur l'appareil, puis proposition
// à valider. Rien n'est enregistré ici : les lignes choisies rejoignent le brouillon de l'éditeur, qui enregistre.
// La photo reste en mémoire : lue, réduite hors du thread principal, analysée, puis relâchée avant la recherche.
@MainActor
@Observable
final class MealPhotoViewModel: Identifiable {
    enum Phase: Equatable, Sendable {
        case choosing
        case loadingPhoto
        case analyzing
        case proposal
        case failed(MealPhotoAnalysisError)
    }

    // Résultats montrés sous chaque ligne après l'analyse.
    static let candidateCount = 3
    // Résultats montrés après une recherche faite par l'utilisateur dans une ligne.
    static let searchResultCount = 5
    // Au-delà, l'analyse est abandonnée (5 à 13 s mesurées à l'essai).
    static let defaultTimeout: Duration = .seconds(60)

    private(set) var phase: Phase = .choosing
    // Ce que montre la photo, en quelques mots (« Poulet grillé, riz et brocolis »).
    private(set) var dish: String?
    private(set) var lines: [MealPhotoLine] = []
    // Photo préparée, montrée pendant l'analyse puis relâchée (RG28).
    private(set) var analyzedImage: CGImage?

    @ObservationIgnored private let analyzer: any MealPhotoAnalyzing
    @ObservationIgnored private let foodRepository: any FoodRepository
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let timeout: Duration
    @ObservationIgnored private let locale: Locale
    // Lignes que le repas peut encore recevoir (50 au plus, RG24).
    @ObservationIgnored private let maximumLineCount: Int
    // Chargement de la photo puis analyse : une seule tâche, annulée par « Fermer », « Annuler » ou une autre photo.
    @ObservationIgnored private var analysisTask: Task<Void, Never>?
    // Recherche des aliments, lancée après l'analyse : elle ne retient ni la photo ni ses données.
    @ObservationIgnored private var candidatesTask: Task<Void, Never>?
    // Numéro de la dernière analyse lancée : une réponse annulée, remplacée ou dépassée est ignorée.
    @ObservationIgnored private var analysisNumber = 0

    init(
        analyzer: any MealPhotoAnalyzing,
        foodRepository: any FoodRepository,
        session: SessionStore,
        maximumLineCount: Int = MealEditorViewModel.maximumLineCount,
        timeout: Duration = MealPhotoViewModel.defaultTimeout,
        locale: Locale = .autoupdatingCurrent
    ) {
        self.analyzer = analyzer
        self.foodRepository = foodRepository
        self.session = session
        self.maximumLineCount = max(0, maximumLineCount)
        self.timeout = timeout
        self.locale = locale
    }

    var isAnalyzing: Bool { phase == .analyzing }

    // Un glissement ne ferme pas la feuille pendant l'analyse ni sur une proposition : « Fermer » reste possible.
    var blocksInteractiveDismiss: Bool { phase == .analyzing || phase == .proposal }

    // Après un échec, « Choisir une autre photo » n'est proposé que si le modèle reste utilisable.
    var canChooseAnotherPhoto: Bool {
        guard case .failed(let error) = phase else { return false }
        return error.allowsAnotherPhoto
    }

    // « Ajouter au repas » : au moins une ligne, et chaque ligne gardée a son aliment et des grammes valables.
    var canConfirm: Bool {
        phase == .proposal && !lines.isEmpty && lines.allSatisfy { $0.choice != nil }
    }

    // Lignes à ajouter au brouillon de l'éditeur.
    var choices: [MealPhotoChoice] {
        guard canConfirm else { return [] }
        return lines.compactMap(\.choice)
    }

    // Énergie des lignes dont l'aliment est choisi, comme l'API (pour 100 g × grammes / 100, arrondie par ligne).
    var chosenKcal: Decimal {
        lines.compactMap { line -> NutritionTotals? in
            guard let food = line.chosenFood, let grams = line.grams, line.hasValidGrams else { return nil }
            return food.per100g.line(grams: grams)
        }.total.kcal
    }

    // Énergie affichée pour un aliment proposé : pour les grammes de la ligne s'ils sont valables, sinon pour 100 g.
    func candidateKcal(_ food: FoodSummary, forLine line: MealPhotoLine) -> Decimal {
        guard line.hasValidGrams, let grams = line.grams else { return food.per100g.kcal }
        return food.per100g.line(grams: grams).kcal
    }

    // Lance la lecture de la photo choisie puis son analyse, en une tâche annulable. `load` lit la photo en mémoire
    // (photothèque ou appareil photo) ; nil si elle n'est pas lisible. Une photo en cours est abandonnée.
    func startAnalysis(loading load: @escaping @Sendable () async throws -> Data?) {
        stopWork()
        let number = analysisNumber
        phase = .loadingPhoto
        analysisTask = Task { [weak self] in
            let data = try? await load()
            // Feuille fermée, analyse annulée ou autre photo choisie pendant la lecture : l'analyseur n'est pas appelé.
            guard let self, number == self.analysisNumber, !Task.isCancelled else { return }
            guard let data else {
                self.phase = .failed(.unreadableImage)
                return
            }
            await self.analyze(data: data, number: number)
        }
    }

    // Analyse d'une photo déjà en mémoire, attendue jusqu'à la fin de la recherche des aliments (tests).
    func analyze(imageData: Data) async {
        startAnalysis(loading: { imageData })
        await waitForAnalysis()
    }

    // Attend l'analyse lancée, puis la recherche des aliments qui la suit (tests).
    func waitForAnalysis() async {
        await analysisTask?.value
        await candidatesTask?.value
    }

    // « Annuler », « Fermer » ou feuille glissée : tout s'arrête, la photo est relâchée, retour au choix.
    func cancelAnalysis() {
        stopWork()
        phase = .choosing
    }

    // « Reprendre une photo » : la proposition est oubliée.
    func restart() {
        cancelAnalysis()
    }

    func choose(foodID: UUID, forLine id: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == id }),
              case .loaded(let foods) = lines[index].candidates,
              foods.contains(where: { $0.id == foodID }) else { return }
        lines[index].chosenFoodID = foodID
    }

    func removeLine(id: UUID) {
        lines.removeAll { $0.id == id }
    }

    func setGramsText(_ text: String, forLine id: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[index].gramsText = NutritionFormat.limitingGramsDecimals(text)
    }

    func setSearchText(_ text: String, forLine id: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[index].searchText = String(text.prefix(FoodSearchViewModel.maximumLength))
    }

    // « Chercher » dans une ligne : les résultats de la recherche de l'app pour le texte saisi, dans la langue de l'app.
    // L'aliment choisi avant est oublié : rien n'est présélectionné.
    func searchAgain(forLine id: UUID) async {
        guard let index = lines.firstIndex(where: { $0.id == id }), let text = lines[index].validSearchText else { return }
        lines[index].isOwnSearch = true
        lines[index].searchText = text
        await search(lineID: id, texts: [text], language: .app, count: Self.searchResultCount)
    }

    // « Réessayer » sous une ligne dont la recherche a échoué : la même recherche est relancée.
    func retryCandidates(forLine id: UUID) async {
        guard let line = lines.first(where: { $0.id == id }) else { return }
        if line.isOwnSearch {
            await search(lineID: id, texts: [line.searchedText], language: .app, count: Self.searchResultCount)
        } else {
            await search(lineID: id, texts: Self.searchTexts(for: line.seenName), language: .fr, count: Self.candidateCount)
        }
    }

    // MARK: - Étapes

    private func stopWork() {
        analysisNumber += 1
        analysisTask?.cancel()
        candidatesTask?.cancel()
        analyzedImage = nil
        dish = nil
        lines = []
    }

    // Réduit la photo hors du thread principal, l'analyse dans le délai, puis lance la recherche des aliments
    // dans une autre tâche : la photo et ses données sont relâchées avant la recherche (RG28).
    private func analyze(data: Data, number: Int) async {
        let image = await MealPhotoImage.preparedOffMainThread(from: data)
        guard number == analysisNumber, !Task.isCancelled else { return }
        guard let image else {
            phase = .failed(.unreadableImage)
            return
        }
        analyzedImage = image
        phase = .analyzing
        let analyzer = analyzer
        let outcome: Result<MealPhotoAnalysis, MealPhotoAnalysisError>
        do {
            outcome = .success(try await MealPhotoDeadline.run(within: timeout) {
                try await analyzer.analyze(image)
            })
        } catch let error as MealPhotoAnalysisError {
            outcome = .failure(error)
        } catch is CancellationError where Task.isCancelled {
            // Analyse annulée par l'utilisateur.
            return
        } catch {
            // Toute autre erreur, y compris une annulation venue du modèle sans annulation de la tâche (M4).
            outcome = .failure(.failed)
        }
        // Analyse annulée ou remplacée pendant l'attente : rien ne change.
        guard number == analysisNumber, !Task.isCancelled else { return }
        // La photo n'est plus utile : elle est relâchée (RG28).
        analyzedImage = nil
        switch outcome {
        case .failure(let error):
            phase = .failed(error)
        case .success(let analysis):
            let proposed = Self.lines(from: analysis, locale: locale).prefix(maximumLineCount)
            guard !proposed.isEmpty else {
                phase = .failed(.nothingSeen)
                return
            }
            let dish = analysis.dish.trimmingCharacters(in: .whitespacesAndNewlines)
            self.dish = dish.isEmpty ? nil : dish
            lines = Array(proposed)
            phase = .proposal
            let requests = lines.map { ($0.id, Self.searchTexts(for: $0.seenName)) }
            candidatesTask = Task { [weak self] in
                await self?.loadCandidates(requests)
            }
        }
    }

    // Recherche des lignes proposées, en parallèle, hors du thread principal ; chaque réponse est appliquée ici.
    private func loadCandidates(_ requests: [(id: UUID, texts: [String])]) async {
        let tickets = requests.compactMap { beginSearch(lineID: $0.id, texts: $0.texts) }
        let repository = foodRepository
        let count = Self.candidateCount
        await withTaskGroup(of: (SearchTicket, Result<[FoodSummary], AppError>?).self) { group in
            for ticket in tickets {
                group.addTask {
                    (ticket, await Self.candidates(searching: ticket.texts, language: .fr, repository: repository, count: count))
                }
            }
            for await (ticket, result) in group {
                apply(result, for: ticket)
            }
        }
    }

    // Une recherche d'une ligne : la réponse n'est appliquée que si rien n'a changé entre-temps.
    private struct SearchTicket: Sendable {
        let lineID: UUID
        let texts: [String]
        let searchNumber: Int
        let analysisNumber: Int
        let generation: SessionGeneration
    }

    // Recherche d'une ligne avec le même dépôt que la recherche de l'app (incompatibles masqués, RG21).
    private func search(lineID id: UUID, texts: [String], language: FoodSearchLanguage, count: Int) async {
        guard let ticket = beginSearch(lineID: id, texts: texts) else { return }
        let result = await Self.candidates(searching: texts, language: language, repository: foodRepository, count: count)
        apply(result, for: ticket)
    }

    // La ligne passe en recherche : l'aliment choisi avant est oublié, rien n'est présélectionné.
    private func beginSearch(lineID id: UUID, texts: [String]) -> SearchTicket? {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return nil }
        lines[index].searchNumber += 1
        lines[index].searchedText = texts.first ?? lines[index].seenName
        lines[index].chosenFoodID = nil
        lines[index].candidates = .loading
        return SearchTicket(
            lineID: id, texts: texts, searchNumber: lines[index].searchNumber,
            analysisNumber: analysisNumber, generation: session.generation
        )
    }

    // Une réponse arrivée après une autre analyse, une autre recherche de la ligne ou un changement de session
    // est ignorée ; une session expirée (401) ferme la session sans rien changer à la ligne.
    private func apply(_ result: Result<[FoodSummary], AppError>?, for ticket: SearchTicket) {
        guard ticket.analysisNumber == analysisNumber, ticket.generation == session.generation, let result,
              let index = lines.firstIndex(where: { $0.id == ticket.lineID }),
              lines[index].searchNumber == ticket.searchNumber else { return }
        switch result {
        case .success(let foods):
            lines[index].candidates = .loaded(foods)
        case .failure(let error):
            if !session.handle(error, from: ticket.generation) {
                lines[index].candidates = .failed(error)
            }
        }
    }

    // Textes cherchés pour un nom vu : le nom entier, puis son premier mot d'au moins 3 lettres s'il en a plusieurs
    // (« tomate cerise » → « tomate »). Bornes de la recherche : 2 à 100 caractères.
    static func searchTexts(for name: String) -> [String] {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(FoodSearchViewModel.maximumLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= FoodSearchViewModel.minimumLength else { return [] }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace || $0 == "'" || $0 == "’" || $0 == "-" })
        guard words.count > 1, let first = words.first(where: { $0.count >= 3 }) else { return [trimmed] }
        return [trimmed, String(first)]
    }

    // Premiers résultats pour un nom, texte après texte ; nil si la tâche a été annulée.
    nonisolated private static func candidates(
        searching texts: [String],
        language: FoodSearchLanguage,
        repository: any FoodRepository,
        count: Int
    ) async -> Result<[FoodSummary], AppError>? {
        for text in texts {
            let query = FoodSearchQuery(text: text, language: language, page: 1, per: count)
            do {
                let page = try await repository.searchFoods(query)
                if !page.items.isEmpty { return .success(Array(page.items.prefix(count))) }
            } catch let error as AppError {
                return .failure(error)
            } catch {
                return nil
            }
        }
        return .success([])
    }

    // Lignes proposées : noms non vides, grammes estimés bornés à 0…5 000 g, champ prérempli entre 1 et 5 000 g.
    private static func lines(from analysis: MealPhotoAnalysis, locale: Locale) -> [MealPhotoLine] {
        analysis.items.compactMap { item in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let estimate = Decimal(min(max(item.estimatedG, 0), 5000))
            let range = MealEditorViewModel.gramsRange
            let grams = min(max(estimate, range.lowerBound), range.upperBound)
            return MealPhotoLine(
                id: UUID(),
                seenName: name,
                estimatedG: estimate,
                gramsText: NutritionFormat.gramsField(grams, locale: locale)
            )
        }
    }
}

// Première issue entre le travail et le délai. Au délai, le travail est annulé et l'appelant n'attend pas qu'il
// rende la main ; l'annulation de l'appelant fait de même.
enum MealPhotoDeadline {
    static func run<T: Sendable>(
        within limit: Duration,
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let race = DeadlineRace<T>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                race.start(continuation, limit: limit, operation: operation)
            }
        } onCancel: {
            race.finish(.failure(CancellationError()))
        }
    }
}

private final class DeadlineRace<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T, any Error>?
        // Issue arrivée avant le départ (annulation immédiate).
        var early: Result<T, any Error>?
        var isFinished = false
        var tasks: [Task<Void, Never>] = []
    }

    private let state = Mutex(State())

    func start(
        _ continuation: CheckedContinuation<T, any Error>,
        limit: Duration,
        operation: @escaping @Sendable () async throws -> T
    ) {
        let early = state.withLock { state -> Result<T, any Error>? in
            if let early = state.early {
                state.isFinished = true
                return early
            }
            state.continuation = continuation
            return nil
        }
        if let early {
            continuation.resume(with: early)
            return
        }
        let work = Task {
            do {
                finish(.success(try await operation()))
            } catch {
                finish(.failure(error))
            }
        }
        let timer = Task {
            do {
                try await Task.sleep(for: limit)
                finish(.failure(MealPhotoAnalysisError.timedOut))
            } catch {
                // Minuterie annulée : le travail a fini avant.
            }
        }
        let isFinished = state.withLock { state -> Bool in
            if state.isFinished { return true }
            state.tasks = [work, timer]
            return false
        }
        if isFinished {
            work.cancel()
            timer.cancel()
        }
    }

    func finish(_ result: Result<T, any Error>) {
        let (continuation, tasks) = state.withLock { state -> (CheckedContinuation<T, any Error>?, [Task<Void, Never>]) in
            guard !state.isFinished else { return (nil, []) }
            guard let continuation = state.continuation else {
                if state.early == nil { state.early = result }
                return (nil, [])
            }
            state.isFinished = true
            state.continuation = nil
            let tasks = state.tasks
            state.tasks = []
            return (continuation, tasks)
        }
        tasks.forEach { $0.cancel() }
        continuation?.resume(with: result)
    }
}
