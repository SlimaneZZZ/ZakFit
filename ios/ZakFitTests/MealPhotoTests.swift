import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import ZakFit

// Photo d'un plat (UC16, US17, RG28) : proposition à valider, sans aliment présélectionné, puis lignes ajoutées au
// brouillon de l'éditeur avec leur estimation et l'origine `photo`.
@MainActor
struct MealPhotoTests {
    private let clock = FixedClock(instant: MealScreenSupport.instant("2026-12-07T10:00:00Z"))
    private let today = LocalDate("2026-12-07")!

    // Image PNG en mémoire, plus grande que la taille d'analyse.
    private static func pngData(width: Int = 2000, height: Int = 1500) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.9, green: 0.5, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func makeProposal(
        analyzer: any MealPhotoAnalyzing = FakeMealPhotoAnalyzer(),
        foods: any FoodRepository = FakeFoodRepository(),
        maximumLineCount: Int = MealEditorViewModel.maximumLineCount,
        timeout: Duration = MealPhotoViewModel.defaultTimeout
    ) -> MealPhotoViewModel {
        MealPhotoViewModel(
            analyzer: analyzer,
            foodRepository: foods,
            session: MealScreenSupport.session(),
            maximumLineCount: maximumLineCount,
            timeout: timeout,
            locale: Locale(identifier: "fr_FR")
        )
    }

    private func makeEditor(
        analyzer: (any MealPhotoAnalyzing)? = FakeMealPhotoAnalyzer(),
        meals: FakeMealRepository? = nil
    ) -> (MealEditorViewModel, FakeMealRepository) {
        let repository = meals ?? FakeMealRepository(clock: clock, meals: [])
        let editor = MealEditorViewModel(
            mealType: .lunch,
            eatenOn: today,
            mealRepository: repository,
            foodRepository: FakeFoodRepository(),
            clock: clock,
            session: MealScreenSupport.session(),
            photoAnalyzer: analyzer
        )
        return (editor, repository)
    }

    private func line(_ viewModel: MealPhotoViewModel, _ name: String) throws -> MealPhotoLine {
        try #require(viewModel.lines.first { $0.seenName == name })
    }

    // MARK: - Disponibilité (US17)

    @Test(arguments: [
        (true, true, true, true),
        (false, true, true, false),
        (true, false, true, false),
        (true, true, false, false),
        (false, false, false, false),
    ])
    func photoIsOfferedOnlyWithIOS27AReadyModelAndVision(system: Bool, model: Bool, vision: Bool, expected: Bool) {
        #expect(MealPhotoAvailability.isAvailable(systemSupportsImages: system, modelIsAvailable: model, modelReadsImages: vision) == expected)
    }

    // Sur le simulateur iOS 26 des tests, la photo n'est jamais proposée.
    @Test func systemAnalyzerIsUnavailableBeforeIOS27() {
        if #unavailable(iOS 27.0) {
            #expect(!SystemMealPhotoAnalyzer().isAvailable)
        }
    }

    @Test func editorOffersPhotoOnlyForANewManualMealWithAnAvailableAnalyzer() async throws {
        #expect(makeEditor().0.offersPhoto)
        #expect(makeEditor().0.makePhotoProposal() != nil)
        #expect(!makeEditor(analyzer: FakeMealPhotoAnalyzer(isAvailable: false)).0.offersPhoto)
        #expect(makeEditor(analyzer: FakeMealPhotoAnalyzer(isAvailable: false)).0.makePhotoProposal() == nil)
        #expect(!makeEditor(analyzer: nil).0.offersPhoto)

        // Modification d'un repas enregistré : pas de photo.
        let meals = FakeMealRepository(clock: clock)
        let meal = try #require(try await meals.meals(on: today).first)
        let edit = MealEditorViewModel(
            meal: meal, mealRepository: meals, foodRepository: FakeFoodRepository(),
            clock: clock, session: MealScreenSupport.session()
        )
        #expect(!edit.offersPhoto)
        #expect(edit.makePhotoProposal() == nil)
    }

    // MARK: - Proposition

    // Une ligne par aliment vu, les résultats de la recherche de l'app dessous, aucun aliment présélectionné.
    @Test func proposalListsSeenFoodsWithSearchResultsAndNothingPreselected() async throws {
        let analyzer = FakeMealPhotoAnalyzer()
        let foods = FakeFoodRepository()
        let viewModel = makeProposal(analyzer: analyzer, foods: foods)
        await viewModel.analyze(imageData: try Self.pngData())

        #expect(viewModel.phase == .proposal)
        #expect(viewModel.dish == "Poulet grillé, riz et brocolis")
        #expect(viewModel.lines.map(\.seenName) == ["poulet", "riz", "brocoli"])
        #expect(viewModel.lines.allSatisfy { $0.chosenFoodID == nil })
        #expect(!viewModel.canConfirm)
        #expect(viewModel.choices.isEmpty)
        #expect(viewModel.chosenKcal == 0)

        let chicken = try line(viewModel, "poulet")
        #expect(chicken.estimatedG == 150)
        #expect(chicken.gramsText == "150")
        #expect(chicken.candidates == .loaded([FakeFoodCatalog.chickenBreast.summary]))
        #expect(try line(viewModel, "riz").candidates == .loaded([FakeFoodCatalog.cookedWhiteRice.summary]))
        // Aucun résultat : la ligne reste « à choisir ».
        #expect(try line(viewModel, "brocoli").candidates == .loaded([]))

        // Même dépôt que la recherche manuelle, incompatibles masqués (RG21), 3 résultats au plus.
        let queries = foods.searchQueries
        #expect(queries.count == 3)
        #expect(queries.allSatisfy { !$0.includeIncompatible && !$0.onlyCustom && $0.per == MealPhotoViewModel.candidateCount })
        #expect(Set(queries.compactMap(\.text)) == ["poulet", "riz", "brocoli"])
    }

    // « Ajouter au repas » n'est actif que si chaque ligne gardée a un aliment ; une ligne sans résultat se retire.
    @Test func confirmationNeedsAFoodOnEveryKeptLine() async throws {
        let viewModel = makeProposal()
        await viewModel.analyze(imageData: try Self.pngData())
        let chicken = try line(viewModel, "poulet")
        let rice = try line(viewModel, "riz")
        let broccoli = try line(viewModel, "brocoli")

        viewModel.choose(foodID: FakeFoodCatalog.chickenBreast.id, forLine: chicken.id)
        #expect(!viewModel.canConfirm)
        viewModel.choose(foodID: FakeFoodCatalog.cookedWhiteRice.id, forLine: rice.id)
        #expect(!viewModel.canConfirm)
        // Un aliment qui n'est pas parmi les résultats de la ligne est ignoré.
        viewModel.choose(foodID: FakeFoodCatalog.banana.id, forLine: broccoli.id)
        #expect(try line(viewModel, "brocoli").chosenFoodID == nil)

        viewModel.removeLine(id: broccoli.id)
        #expect(viewModel.canConfirm)
        let choices = viewModel.choices
        #expect(choices.count == 2)
        #expect(choices[0] == MealPhotoChoice(food: FakeFoodCatalog.chickenBreast.summary, grams: 150, estimatedG: 150))
        #expect(choices[1] == MealPhotoChoice(food: FakeFoodCatalog.cookedWhiteRice.summary, grams: 180, estimatedG: 180))
        // Poulet 141 × 1,5 = 211,5 ; riz 155 × 1,8 = 279.
        #expect(viewModel.chosenKcal == Decimal(string: "490.5"))

        // Toutes les lignes retirées : rien à ajouter.
        viewModel.removeLine(id: chicken.id)
        viewModel.removeLine(id: rice.id)
        #expect(!viewModel.canConfirm)
    }

    // Les grammes se modifient ; hors de 1 à 5 000 g ou illisibles, la validation est bloquée. L'estimation ne change pas.
    @Test func gramsAreEditableAndChecked() async throws {
        let viewModel = makeProposal(analyzer: FakeMealPhotoAnalyzer(result: .success(MealPhotoAnalysis(
            dish: "Riz", items: [.init(name: "riz", estimatedG: 180)]
        ))))
        await viewModel.analyze(imageData: try Self.pngData())
        let rice = try line(viewModel, "riz")
        viewModel.choose(foodID: FakeFoodCatalog.cookedWhiteRice.id, forLine: rice.id)
        #expect(viewModel.canConfirm)

        for invalid in ["0", "", "abc", "5000,5", "0,5"] {
            viewModel.setGramsText(invalid, forLine: rice.id)
            #expect(!viewModel.canConfirm, "\(invalid)")
        }
        viewModel.setGramsText("250,555", forLine: rice.id)
        #expect(try line(viewModel, "riz").gramsText == "250,55")
        #expect(viewModel.canConfirm)
        #expect(viewModel.choices == [MealPhotoChoice(food: FakeFoodCatalog.cookedWhiteRice.summary, grams: Decimal(string: "250.55")!, estimatedG: 180)])
    }

    // Estimations hors bornes : `estimatedG` borné à 0…5 000 g comme l'API, champ prérempli entre 1 et 5 000 g ;
    // noms vides ignorés ; le repas ne reçoit pas plus de lignes qu'il n'en reste.
    @Test func estimatesAreBoundedAndLinesLimited() async throws {
        let analysis = MealPhotoAnalysis(dish: " ", items: [
            .init(name: "pâtes", estimatedG: 9000),
            .init(name: "  ", estimatedG: 50),
            .init(name: "sauce", estimatedG: 0),
            .init(name: "fromage", estimatedG: 20),
        ])
        let viewModel = makeProposal(analyzer: FakeMealPhotoAnalyzer(result: .success(analysis)), maximumLineCount: 2)
        await viewModel.analyze(imageData: try Self.pngData())

        #expect(viewModel.dish == nil)
        #expect(viewModel.lines.map(\.seenName) == ["pâtes", "sauce"])
        #expect(viewModel.lines[0].estimatedG == 5000)
        #expect(viewModel.lines[0].gramsText == "5000")
        #expect(viewModel.lines[1].estimatedG == 0)
        #expect(viewModel.lines[1].gramsText == "1")
    }

    // Nom de plusieurs mots sans résultat : la recherche repart avec son premier mot (« poulet rôti » → « poulet »).
    @Test func searchFallsBackToTheFirstWord() async throws {
        #expect(MealPhotoViewModel.searchTexts(for: " tomate cerise ") == ["tomate cerise", "tomate"])
        #expect(MealPhotoViewModel.searchTexts(for: "riz") == ["riz"])
        #expect(MealPhotoViewModel.searchTexts(for: "x").isEmpty)
        #expect(MealPhotoViewModel.searchTexts(for: "pain d'épice") == ["pain d'épice", "pain"])
        #expect(MealPhotoViewModel.searchTexts(for: String(repeating: "a", count: 150)).first?.count == 100)

        let foods = FakeFoodRepository()
        let viewModel = makeProposal(
            analyzer: FakeMealPhotoAnalyzer(result: .success(MealPhotoAnalysis(dish: "", items: [.init(name: "poulet rôti", estimatedG: 120)]))),
            foods: foods
        )
        await viewModel.analyze(imageData: try Self.pngData())
        #expect(try line(viewModel, "poulet rôti").candidates == .loaded([FakeFoodCatalog.chickenBreast.summary]))
        #expect(foods.searchQueries.compactMap(\.text) == ["poulet rôti", "poulet"])
    }

    // Recherche en échec : la ligne le dit et se relance.
    @Test func failedSearchCanBeRetried() async throws {
        let foods = FakeFoodRepository(failure: .network)
        let viewModel = makeProposal(foods: foods)
        await viewModel.analyze(imageData: try Self.pngData())
        let chicken = try line(viewModel, "poulet")
        #expect(chicken.candidates == .failed(.network))
        #expect(viewModel.phase == .proposal)

        foods.setFailure(nil)
        await viewModel.retryCandidates(forLine: chicken.id)
        #expect(try line(viewModel, "poulet").candidates == .loaded([FakeFoodCatalog.chickenBreast.summary]))
    }

    // MARK: - Photo en mémoire (RG28)

    // La photo est réduite à 1 024 px de côté au plus, puis relâchée dès la fin de l'analyse.
    @Test func photoIsResizedThenReleased() async throws {
        let analyzer = FakeMealPhotoAnalyzer()
        let viewModel = makeProposal(analyzer: analyzer)
        await viewModel.analyze(imageData: try Self.pngData(width: 2000, height: 1500))
        let size = try #require(analyzer.lastImageSize)
        #expect(size.width == 1024)
        #expect(size.height == 768)
        #expect(viewModel.analyzedImage == nil)
    }

    @Test func unreadableImageIsNotAnalyzed() async {
        let analyzer = FakeMealPhotoAnalyzer()
        let viewModel = makeProposal(analyzer: analyzer)
        await viewModel.analyze(imageData: Data("pas une image".utf8))
        #expect(viewModel.phase == .failed(.unreadableImage))
        #expect(analyzer.callCount == 0)
    }

    // MARK: - Erreurs et annulation

    @Test(arguments: [MealPhotoAnalysisError.unavailable, .refused, .failed, .nothingSeen, .busy, .tooComplex, .timedOut])
    func analysisErrorsAreShown(error: MealPhotoAnalysisError) async throws {
        let viewModel = makeProposal(analyzer: FakeMealPhotoAnalyzer(result: .failure(error)))
        await viewModel.analyze(imageData: try Self.pngData())
        #expect(viewModel.phase == .failed(error))
        #expect(viewModel.lines.isEmpty)
        #expect(viewModel.analyzedImage == nil)
        #expect(!viewModel.canConfirm)
        // Modèle indisponible : seule la saisie à la main est proposée (M6, règle sortie de la vue).
        #expect(viewModel.canChooseAnotherPhoto == (error != .unavailable))

        // « Choisir une autre photo » : retour au choix.
        viewModel.restart()
        #expect(viewModel.phase == .choosing)
    }

    @Test func noFoodSeenIsAnError() async throws {
        let viewModel = makeProposal(analyzer: FakeMealPhotoAnalyzer(result: .success(MealPhotoAnalysis(dish: "Une table", items: []))))
        await viewModel.analyze(imageData: try Self.pngData())
        #expect(viewModel.phase == .failed(.nothingSeen))
    }

    @Test func slowAnalysisTimesOut() async throws {
        let analyzer = FakeMealPhotoAnalyzer(delay: .seconds(30))
        let viewModel = makeProposal(analyzer: analyzer, timeout: .milliseconds(50))
        let start = ContinuousClock.now
        await viewModel.analyze(imageData: try Self.pngData())
        #expect(viewModel.phase == .failed(.timedOut))
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    // Un travail qui ignore l'annulation ne retient pas l'appelant au-delà du délai.
    @Test func deadlineDoesNotWaitForAnUncooperativeOperation() async {
        let start = ContinuousClock.now
        await #expect(throws: MealPhotoAnalysisError.timedOut) {
            try await MealPhotoDeadline.run(within: .milliseconds(50)) { () async throws -> Int in
                // Attente active qui ne regarde pas l'annulation.
                let end = ContinuousClock.now + .seconds(2)
                while ContinuousClock.now < end { await Task.yield() }
                return 1
            }
        }
        #expect(ContinuousClock.now - start < .seconds(1))
        let value = try? await MealPhotoDeadline.run(within: .seconds(5)) { 42 }
        #expect(value == 42)
    }

    // « Annuler » pendant l'analyse : retour au choix, photo relâchée, la réponse tardive est ignorée.
    @Test func analysisCanBeCancelled() async throws {
        let analyzer = FakeMealPhotoAnalyzer(delay: .seconds(30))
        let viewModel = makeProposal(analyzer: analyzer)
        let png = try Self.pngData()
        viewModel.startAnalysis { png }
        while viewModel.phase != .analyzing { await Task.yield() }
        #expect(viewModel.isAnalyzing)
        #expect(viewModel.analyzedImage != nil)

        viewModel.cancelAnalysis()
        #expect(viewModel.phase == .choosing)
        #expect(viewModel.analyzedImage == nil)
        await viewModel.waitForAnalysis()
        #expect(viewModel.phase == .choosing)
        #expect(viewModel.lines.isEmpty)
    }

    // Relecture du 09/12, M1 : chaque échec du modèle a son message ; ressources absentes = indisponible.
    @Test(arguments: [
        (MealPhotoModelFailure.assetsUnavailable, MealPhotoAnalysisError.unavailable),
        (.unsupportedCapability, .unavailable),
        (.unsupportedLanguage, .unavailable),
        (.guardrailViolation, .refused),
        (.refusal, .refused),
        (.contextSizeExceeded, .tooComplex),
        (.rateLimited, .busy),
        (.concurrentRequests, .busy),
        (.timeout, .timedOut),
        (.other, .failed),
    ])
    func modelFailuresAreClassified(failure: MealPhotoModelFailure, expected: MealPhotoAnalysisError) {
        #expect(MealPhotoAnalysisError(failure) == expected)
    }

    @Test func everyModelFailureIsClassified() {
        #expect(MealPhotoModelFailure.allCases.count == 10)
    }

    // Relecture du 09/12, M4 : une annulation venue du modèle, sans annulation de la tâche, n'immobilise pas l'écran.
    @Test func frameworkCancellationWithoutUserCancellationShowsAnError() async throws {
        let viewModel = makeProposal(analyzer: CancellingMealPhotoAnalyzer())
        await viewModel.analyze(imageData: try Self.pngData())
        #expect(viewModel.phase == .failed(.failed))
        #expect(viewModel.analyzedImage == nil)
    }

    // Relecture du 09/12, I2 : feuille fermée pendant la lecture de la photo ; l'analyseur n'est jamais appelé,
    // même si la photothèque rend l'image après coup.
    @Test(.timeLimit(.minutes(1))) func closingWhileThePhotoLoadsNeverCallsTheAnalyzer() async throws {
        let analyzer = FakeMealPhotoAnalyzer()
        let viewModel = makeProposal(analyzer: analyzer)
        let photo = Gate<Data>()
        let png = try Self.pngData()
        viewModel.startAnalysis { try await photo.wait() }
        #expect(viewModel.phase == .loadingPhoto)
        #expect(!viewModel.blocksInteractiveDismiss)
        await letTaskStart()

        // « Fermer », ou feuille glissée (onDisappear).
        viewModel.cancelAnalysis()
        photo.respond(.success(png))
        await viewModel.waitForAnalysis()
        await letTaskStart()
        #expect(analyzer.callCount == 0)
        #expect(viewModel.phase == .choosing)
        #expect(viewModel.analyzedImage == nil)
        #expect(viewModel.lines.isEmpty)
    }

    // Une autre photo choisie pendant la lecture de la première : seule la dernière est analysée.
    @Test(.timeLimit(.minutes(1))) func anotherPhotoReplacesThePhotoBeingLoaded() async throws {
        let analyzer = FakeMealPhotoAnalyzer()
        let viewModel = makeProposal(analyzer: analyzer)
        let firstPhoto = Gate<Data>()
        let png = try Self.pngData()
        viewModel.startAnalysis { try await firstPhoto.wait() }
        await letTaskStart()
        viewModel.startAnalysis { png }
        await viewModel.waitForAnalysis()
        #expect(viewModel.phase == .proposal)
        #expect(analyzer.callCount == 1)

        firstPhoto.respond(.success(png))
        await letTaskStart()
        #expect(analyzer.callCount == 1)
        #expect(viewModel.phase == .proposal)
    }

    // La photothèque ne rend rien : image illisible, sans appel à l'analyseur.
    @Test func photoThatCannotBeLoadedIsAnError() async {
        let analyzer = FakeMealPhotoAnalyzer()
        let viewModel = makeProposal(analyzer: analyzer)
        viewModel.startAnalysis { nil }
        await viewModel.waitForAnalysis()
        #expect(viewModel.phase == .failed(.unreadableImage))
        #expect(analyzer.callCount == 0)
    }

    // Relecture du 09/12, M3 : le modèle rend sa réponse après « Annuler » ; elle est ignorée.
    @Test(.timeLimit(.minutes(1))) func lateAnswerAfterCancellationIsIgnored() async throws {
        let analyzer = LateMealPhotoAnalyzer()
        let foods = FakeFoodRepository()
        let viewModel = makeProposal(analyzer: analyzer, foods: foods)
        let png = try Self.pngData()
        viewModel.startAnalysis { png }
        while analyzer.callCount < 1 { await Task.yield() }
        #expect(viewModel.isAnalyzing)

        viewModel.cancelAnalysis()
        analyzer.respond(.sample)
        await viewModel.waitForAnalysis()
        await letTaskStart()
        #expect(viewModel.phase == .choosing)
        #expect(viewModel.dish == nil)
        #expect(viewModel.lines.isEmpty)
        #expect(foods.searchQueries.isEmpty)
    }

    // Une nouvelle photo remplace l'analyse en cours : la réponse tardive de l'ancienne est ignorée.
    @Test(.timeLimit(.minutes(1))) func newAnalysisReplacesTheOldOne() async throws {
        let analyzer = LateMealPhotoAnalyzer()
        let viewModel = makeProposal(analyzer: analyzer)
        let png = try Self.pngData()
        viewModel.startAnalysis { png }
        while analyzer.callCount < 1 { await Task.yield() }
        viewModel.startAnalysis { png }
        while analyzer.callCount < 2 { await Task.yield() }

        // La première réponse va à l'ancienne analyse, la seconde à la nouvelle.
        analyzer.respond(MealPhotoAnalysis(dish: "Ancienne photo", items: [.init(name: "riz", estimatedG: 90)]))
        analyzer.respond(.sample)
        await viewModel.waitForAnalysis()
        await letTaskStart()
        #expect(viewModel.dish == MealPhotoAnalysis.sample.dish)
        #expect(viewModel.lines.map(\.seenName) == ["poulet", "riz", "brocoli"])
    }

    // Relecture du 09/12, M3 : jeton expiré (401) pendant la recherche des aliments ; la session se ferme
    // et rien n'est appliqué aux lignes.
    @Test func expiredSessionDuringTheFoodSearchEndsTheSession() async throws {
        let session = MealScreenSupport.session()
        let viewModel = MealPhotoViewModel(
            analyzer: FakeMealPhotoAnalyzer(),
            foodRepository: FakeFoodRepository(failure: .unauthorized),
            session: session,
            locale: Locale(identifier: "fr_FR")
        )
        await viewModel.analyze(imageData: try Self.pngData())
        #expect(session.state == .signedOut(.logIn(notice: .sessionExpired)))
        #expect(viewModel.phase == .proposal)
        #expect(viewModel.lines.count == 3)
        #expect(viewModel.lines.allSatisfy { $0.candidates == .loading })
    }

    // Relecture du 09/12, M2 : la photo réduite et les données lues sont relâchées dès la fin de l'analyse,
    // pendant que la recherche des aliments attend encore.
    @Test(.timeLimit(.minutes(1))) func photoIsReleasedBeforeTheFoodSearch() async throws {
        let foods = GatedFoodRepository()
        let viewModel = makeProposal(foods: foods)
        var bytes: PhotoBytes? = PhotoBytes(data: try Self.pngData())
        weak let releasedBytes = bytes
        viewModel.startAnalysis { [bytes] in bytes?.data }
        bytes = nil
        while viewModel.phase != .proposal { await Task.yield() }
        await letTaskStart()

        #expect(viewModel.lines.allSatisfy { $0.candidates == .loading })
        #expect(viewModel.analyzedImage == nil)
        #expect(releasedBytes == nil)

        for name in ["poulet", "riz", "brocoli"] {
            foods.respond(GatedFoodRepository.key(name, per: MealPhotoViewModel.candidateCount), Page(items: [], page: 1, per: 3, total: 0))
        }
        await viewModel.waitForAnalysis()
        #expect(viewModel.lines.allSatisfy { $0.candidates == .loaded([]) })
    }

    // MARK: - Recherche d'un autre nom dans une ligne

    // « brocoli » ne trouve rien : l'utilisateur cherche un autre nom dans la ligne, avec la recherche de l'app,
    // et choisit lui-même ; une nouvelle recherche oublie l'aliment choisi.
    @Test func lineCanSearchAnotherNameWithoutPreselection() async throws {
        let foods = FakeFoodRepository()
        let viewModel = makeProposal(foods: foods)
        await viewModel.analyze(imageData: try Self.pngData())
        let broccoli = try line(viewModel, "brocoli")
        #expect(broccoli.searchText == "brocoli")
        #expect(broccoli.candidates == .loaded([]))

        // Trop court : rien n'est cherché.
        viewModel.setSearchText(" b ", forLine: broccoli.id)
        #expect(try line(viewModel, "brocoli").validSearchText == nil)
        await viewModel.searchAgain(forLine: broccoli.id)
        #expect(foods.searchQueries.count == 3)

        viewModel.setSearchText("  banane ", forLine: broccoli.id)
        await viewModel.searchAgain(forLine: broccoli.id)
        let searched = try line(viewModel, "brocoli")
        #expect(searched.candidates == .loaded([FakeFoodCatalog.banana.summary]))
        #expect(searched.chosenFoodID == nil)
        #expect(searched.searchedText == "banane")
        #expect(searched.searchText == "banane")
        let query = try #require(foods.searchQueries.last)
        #expect(query.text == "banane")
        #expect(query.per == MealPhotoViewModel.searchResultCount)
        #expect(query.language == .app)
        #expect(!query.includeIncompatible && !query.onlyCustom)

        viewModel.choose(foodID: FakeFoodCatalog.banana.id, forLine: broccoli.id)
        viewModel.choose(foodID: FakeFoodCatalog.chickenBreast.id, forLine: try line(viewModel, "poulet").id)
        viewModel.choose(foodID: FakeFoodCatalog.cookedWhiteRice.id, forLine: try line(viewModel, "riz").id)
        #expect(viewModel.canConfirm)
        #expect(viewModel.choices.last == MealPhotoChoice(food: FakeFoodCatalog.banana.summary, grams: 120, estimatedG: 120))

        // Nouvelle recherche dans la ligne du poulet : l'aliment choisi est oublié, rien n'est présélectionné.
        let chicken = try line(viewModel, "poulet")
        viewModel.setSearchText("riz", forLine: chicken.id)
        await viewModel.searchAgain(forLine: chicken.id)
        #expect(try line(viewModel, "poulet").chosenFoodID == nil)
        #expect(try line(viewModel, "poulet").candidates == .loaded([FakeFoodCatalog.cookedWhiteRice.summary]))
        #expect(!viewModel.canConfirm)
    }

    // Deux recherches de suite dans une ligne : la réponse de la plus ancienne, arrivée en dernier, est ignorée.
    @Test(.timeLimit(.minutes(1))) func olderLineSearchArrivingLateIsIgnored() async throws {
        let foods = GatedFoodRepository()
        let viewModel = makeProposal(foods: foods)
        let png = try Self.pngData()
        viewModel.startAnalysis { png }
        while viewModel.phase != .proposal { await Task.yield() }
        for name in ["poulet", "riz", "brocoli"] {
            foods.respond(GatedFoodRepository.key(name, per: MealPhotoViewModel.candidateCount), Page(items: [], page: 1, per: 3, total: 0))
        }
        await viewModel.waitForAnalysis()
        let id = try line(viewModel, "brocoli").id
        let per = MealPhotoViewModel.searchResultCount

        viewModel.setSearchText("pain", forLine: id)
        let first = Task { await viewModel.searchAgain(forLine: id) }
        await letTaskStart()
        viewModel.setSearchText("banane", forLine: id)
        let second = Task { await viewModel.searchAgain(forLine: id) }
        await letTaskStart()

        foods.respond(GatedFoodRepository.key("banane", per: per), Page(items: [FakeFoodCatalog.banana.summary], page: 1, per: per, total: 1))
        await second.value
        foods.respond(GatedFoodRepository.key("pain", per: per), Page(items: [FakeFoodCatalog.wholemealSandwichBread.summary], page: 1, per: per, total: 1))
        await first.value
        #expect(try line(viewModel, "brocoli").candidates == .loaded([FakeFoodCatalog.banana.summary]))
        #expect(try line(viewModel, "brocoli").searchedText == "banane")
    }

    // Une recherche saisie qui échoue se relance avec le même texte.
    @Test func failedLineSearchIsRetriedWithTheSameText() async throws {
        let foods = FakeFoodRepository()
        let viewModel = makeProposal(foods: foods)
        await viewModel.analyze(imageData: try Self.pngData())
        let broccoli = try line(viewModel, "brocoli")
        foods.setFailure(.network)
        viewModel.setSearchText("banane", forLine: broccoli.id)
        await viewModel.searchAgain(forLine: broccoli.id)
        #expect(try line(viewModel, "brocoli").candidates == .failed(.network))

        foods.setFailure(nil)
        await viewModel.retryCandidates(forLine: broccoli.id)
        #expect(try line(viewModel, "brocoli").candidates == .loaded([FakeFoodCatalog.banana.summary]))
        #expect(foods.searchQueries.last?.text == "banane")
    }

    // Énergie affichée sous un aliment proposé : pour les grammes de la ligne, ou pour 100 g s'ils sont invalides.
    @Test func candidateEnergyFollowsTheLineGrams() async throws {
        let viewModel = makeProposal()
        await viewModel.analyze(imageData: try Self.pngData())
        let chicken = try line(viewModel, "poulet")
        #expect(viewModel.candidateKcal(FakeFoodCatalog.chickenBreast.summary, forLine: chicken) == Decimal(string: "211.5"))
        viewModel.setGramsText("0", forLine: chicken.id)
        #expect(viewModel.candidateKcal(FakeFoodCatalog.chickenBreast.summary, forLine: try line(viewModel, "poulet")) == 141)
    }

    // MARK: - Éditeur et enregistrement

    // Les lignes choisies rejoignent le brouillon en grammes, avec leur estimation ; le repas devient d'origine photo
    // et s'enregistre comme d'habitude, avec `estimatedG` par ligne.
    @Test func chosenLinesJoinTheDraftAndThePhotoMealIsSaved() async throws {
        let (editor, meals) = makeEditor()
        editor.addLine(food: FakeFoodCatalog.banana, quantity: .grams(100))
        #expect(editor.origin == .manual)

        let proposal = try #require(editor.makePhotoProposal())
        await proposal.analyze(imageData: try Self.pngData())
        proposal.choose(foodID: FakeFoodCatalog.chickenBreast.id, forLine: try line(proposal, "poulet").id)
        proposal.setGramsText("200", forLine: try line(proposal, "poulet").id)
        proposal.choose(foodID: FakeFoodCatalog.cookedWhiteRice.id, forLine: try line(proposal, "riz").id)
        proposal.removeLine(id: try line(proposal, "brocoli").id)

        #expect(editor.addPhotoLines(proposal.choices) == 2)
        #expect(editor.origin == .photo)
        #expect(editor.lines.count == 3)
        let chicken = try #require(editor.lines.first { $0.foodID == FakeFoodCatalog.chickenBreast.id })
        #expect(chicken.quantity == .grams(200))
        #expect(chicken.estimatedG == 150)
        #expect(chicken.values.kcal == 282)
        #expect(editor.draft.lines.map(\.estimatedG) == [nil, 150, 180])
        #expect(editor.hasChanges)

        // La quantité change dans la fiche : l'estimation reste celle de la photo.
        #expect(editor.setQuantity(.grams(220), forLine: chicken.id, food: FakeFoodCatalog.chickenBreast))
        #expect(editor.lines.first { $0.foodID == FakeFoodCatalog.chickenBreast.id }?.estimatedG == 150)

        #expect(await editor.save())
        let meal = try #require(try await meals.meals(on: today).first)
        #expect(meal.origin == .photo)
        #expect(meal.lines.first { $0.foodID == FakeFoodCatalog.chickenBreast.id }?.estimatedG == 150)
        #expect(meal.lines.first { $0.foodID == FakeFoodCatalog.cookedWhiteRice.id }?.estimatedG == 180)
        #expect(meal.lines.first { $0.foodID == FakeFoodCatalog.banana.id }?.estimatedG == nil)
    }

    // Les lignes photo retirées avant l'enregistrement : le repas redevient manuel.
    @Test func removingEveryPhotoLineMakesTheMealManualAgain() throws {
        let (editor, _) = makeEditor()
        editor.addPhotoLines([MealPhotoChoice(food: FakeFoodCatalog.banana.summary, grams: 120, estimatedG: 110)])
        #expect(editor.origin == .photo)
        let line = try #require(editor.lines.first)
        editor.removeLine(id: line.id)
        #expect(editor.origin == .manual)
    }

    // Repas presque plein (50 lignes au plus) : seules les lignes qui tiennent sont ajoutées.
    @Test func photoLinesRespectTheLineLimit() throws {
        let (editor, _) = makeEditor()
        for _ in 0..<(MealEditorViewModel.maximumLineCount - 1) {
            editor.addLine(food: FakeFoodCatalog.banana, quantity: .grams(10))
        }
        #expect(editor.makePhotoProposal() != nil)
        let choice = MealPhotoChoice(food: FakeFoodCatalog.cookedWhiteRice.summary, grams: 100, estimatedG: 100)
        #expect(editor.addPhotoLines([choice, choice]) == 1)
        #expect(editor.lines.count == MealEditorViewModel.maximumLineCount)
        #expect(!editor.canUsePhoto)
        #expect(editor.makePhotoProposal() == nil)
    }

    // Le faux dépôt suit l'API : `estimatedG` refusé hors photo (MealsError.estimatedOnlyForPhoto), borné à 5 000 g.
    @Test func fakeRepositoryRefusesEstimatesOutsidePhotoMeals() async throws {
        let meals = FakeMealRepository(clock: clock, meals: [])
        let line = MealLineInput(foodID: FakeFoodCatalog.banana.id, quantity: .grams(100), estimatedG: 90)
        let draft = MealDraft(mealType: .lunch, eatenOn: today, lines: [line])
        await #expect(throws: AppError.self) { try await meals.createMeal(draft, origin: .manual) }
        var tooHeavy = draft
        tooHeavy.lines[0].estimatedG = 5001
        await #expect(throws: AppError.self) { try await meals.createMeal(tooHeavy, origin: .photo) }
        let meal = try await meals.createMeal(draft, origin: .photo)
        #expect(meal.lines.first?.estimatedG == 90)
    }
}

// L'appareil photo (sur un vrai appareil) demande sa raison d'usage, en français et en anglais.
struct MealPhotoInfoPlistTests {
    @Test func cameraUsageDescriptionSaysThePhotoStaysOnTheDevice() throws {
        let french = try #require(Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String)
        #expect(french.contains("jamais envoyée ni conservée"))
        let path = try #require(Bundle.main.path(forResource: "InfoPlist", ofType: "strings", inDirectory: nil, forLocalization: "en"))
        let strings = try #require(NSDictionary(contentsOfFile: path) as? [String: String])
        #expect(strings["NSCameraUsageDescription"]?.contains("never sent or kept") == true)
    }
}

// Encodage des corps : `estimatedG` part dans le POST d'un repas photo, jamais dans un autre POST ni dans le PUT.
struct MealPhotoEncodingTests {
    private let day = LocalDate("2026-12-07")!

    private func repository(_ api: StubAPI) -> APIMealRepository {
        APIMealRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
    }

    @Test func photoMealSendsEstimatedGramsOnCreation() async throws {
        let api = StubAPI(status: 201, json: MealFixtures.mealJSON)
        let oatID = try #require(UUID(uuidString: MealFixtures.oatFoodID))
        let eggID = try #require(UUID(uuidString: MealFixtures.eggFoodID))
        let draft = MealDraft(mealType: .lunch, eatenOn: day, lines: [
            MealLineInput(foodID: oatID, quantity: .grams(60), estimatedG: Decimal(string: "55.5")),
            MealLineInput(foodID: eggID, quantity: .grams(100)),
        ])
        _ = try await repository(api).createMeal(draft, origin: .photo)

        let body = try #require(api.requests.first).jsonBody()
        #expect(body["origin"] as? String == "photo")
        let items = try #require(body["items"] as? [[String: Any]])
        #expect(Set(items[0].keys) == ["foodID", "quantityG", "estimatedG"])
        #expect((items[0]["estimatedG"] as? NSNumber)?.decimalValue == Decimal(string: "55.5"))
        #expect(Set(items[1].keys) == ["foodID", "quantityG"])
    }

    @Test func otherOriginsNeverSendEstimatedGrams() async throws {
        let api = StubAPI(status: 201, json: MealFixtures.mealJSON)
        let oatID = try #require(UUID(uuidString: MealFixtures.oatFoodID))
        let draft = MealDraft(mealType: .lunch, eatenOn: day, lines: [
            MealLineInput(foodID: oatID, quantity: .grams(60), estimatedG: 55),
        ])
        _ = try await repository(api).createMeal(draft, origin: .manual)
        let body = try #require(api.requests.first).jsonBody()
        let items = try #require(body["items"] as? [[String: Any]])
        #expect(items[0]["estimatedG"] == nil)
    }

    @Test func updateNeverSendsEstimatedGrams() async throws {
        let api = StubAPI(status: 200, json: MealFixtures.mealJSON)
        let mealID = try #require(UUID(uuidString: MealFixtures.mealID))
        let oatID = try #require(UUID(uuidString: MealFixtures.oatFoodID))
        let lineID = try #require(UUID(uuidString: MealFixtures.oatLineID))
        let draft = MealDraft(mealType: .lunch, eatenOn: day, lines: [
            MealLineInput(id: lineID, foodID: oatID, quantity: .grams(60), estimatedG: 55),
            MealLineInput(foodID: oatID, quantity: .grams(20), estimatedG: 25),
        ])
        _ = try await repository(api).updateMeal(id: mealID, with: draft)
        let body = try #require(api.requests.first).jsonBody()
        #expect(body["origin"] == nil)
        let items = try #require(body["items"] as? [[String: Any]])
        #expect(items.allSatisfy { $0["estimatedG"] == nil })
    }
}

// Données d'une photo, suivies par une référence faible pour vérifier qu'elles sont relâchées.
private final class PhotoBytes: Sendable {
    let data: Data
    init(data: Data) { self.data = data }
}

// Modèle qui rend sa réponse quand le test le décide, sans regarder l'annulation (réponse tardive).
private final class LateMealPhotoAnalyzer: MealPhotoAnalyzing {
    let isAvailable = true
    private let gate = Gate<MealPhotoAnalysis>()
    private let calls = Mutex(0)

    var callCount: Int { calls.withLock { $0 } }

    func respond(_ analysis: MealPhotoAnalysis) {
        gate.respond(.success(analysis))
    }

    func analyze(_ image: CGImage) async throws -> MealPhotoAnalysis {
        calls.withLock { $0 += 1 }
        return try await gate.wait()
    }
}

// Modèle qui lève une annulation de lui-même, sans que la tâche soit annulée.
private struct CancellingMealPhotoAnalyzer: MealPhotoAnalyzing {
    let isAvailable = true

    func analyze(_ image: CGImage) async throws -> MealPhotoAnalysis {
        throw CancellationError()
    }
}
