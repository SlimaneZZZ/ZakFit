import CoreGraphics
import Foundation
import Observation
import PhotosUI
import SwiftUI
import UIKit

// Aliment choisi pour une ligne de la proposition, avec les grammes gardés et l'estimation de l'analyse.
struct MealPhotoChoice: Equatable {
    let food: FoodSummary
    let grams: Decimal
    // Grammes estimés par l'analyse, enregistrés avec la ligne (`estimatedG`, RG28).
    let estimatedG: Decimal
}

// Une ligne de la proposition : un aliment vu sur la photo, ses grammes, et les aliments de la base trouvés pour son nom.
// Aucun aliment n'est présélectionné : l'utilisateur choisit, cherche un autre nom, ou retire la ligne.
struct MealPhotoLine: Equatable, Identifiable {
    let id = UUID()
    // Nom vu sur la photo (« poulet »), affiché tel quel.
    let seenName: String
    // Grammes estimés par l'analyse, bornés de 0 à 5 000 g comme l'API (RG28).
    let estimatedG: Decimal
    // Champ des grammes, prérempli avec l'estimation, modifiable.
    var gramsText: String
    // Champ de recherche de la ligne, prérempli avec le nom vu.
    var searchText: String
    // Texte de la dernière recherche, montré quand rien n'est trouvé.
    var searchedText: String
    var candidates: LoadState<[FoodSummary]> = .loading
    var chosenFoodID: UUID?

    // Grammes du champ, arrondis à 2 décimales comme l'API. nil si le champ n'est pas un nombre.
    var grams: Decimal? {
        NutritionFormat.decimal(from: gramsText)?.rounded(scale: NutritionFormat.gramsFractionDigits)
    }

    @MainActor
    var hasValidGrams: Bool {
        grams.map { MealEditorViewModel.gramsRange.contains($0) } ?? false
    }

    var chosenFood: FoodSummary? {
        guard case .loaded(let foods) = candidates else { return nil }
        return foods.first { $0.id == chosenFoodID }
    }

    // L'aliment choisi et des grammes valables : la ligne peut rejoindre le repas.
    @MainActor
    var choice: MealPhotoChoice? {
        guard let food = chosenFood, let grams, hasValidGrams else { return nil }
        return MealPhotoChoice(food: food, grams: grams, estimatedG: estimatedG)
    }
}

// Feuille « Photo d'un plat » (UC16, US17, RG28) : choix de la photo, analyse sur l'iPhone, puis proposition à valider.
// Rien n'est enregistré ici : les lignes choisies rejoignent le brouillon de l'éditeur, qui enregistre.
@MainActor
@Observable
final class MealPhotoViewModel: Identifiable {
    enum Phase: Equatable {
        case choosing
        case analyzing
        case proposal
        case failed
    }

    // Résultats montrés sous chaque ligne après l'analyse, puis après une recherche de l'utilisateur.
    static let candidateCount = 3
    static let searchResultCount = 5

    private(set) var phase: Phase = .choosing
    // Ce que montre la photo, en quelques mots (« Poulet grillé, riz et brocolis »).
    private(set) var dish: String?
    // Modifiables par la vue : grammes, texte cherché et aliment choisi de chaque ligne.
    var lines: [MealPhotoLine] = []
    // Photo montrée pendant l'analyse, puis relâchée (RG28).
    private(set) var image: CGImage?

    private let analyzer = MealPhotoAnalyzer()
    private let foodService: FoodService
    private let session: SessionStore
    // Lignes que le repas peut encore recevoir (50 au plus, RG24).
    private let maximumLineCount: Int

    init(foodService: FoodService, session: SessionStore, maximumLineCount: Int = MealEditorViewModel.maximumLineCount) {
        self.foodService = foodService
        self.session = session
        self.maximumLineCount = maximumLineCount
    }

    // « Ajouter au repas » : au moins une ligne, et chaque ligne gardée a son aliment et des grammes valables.
    var canConfirm: Bool {
        phase == .proposal && !lines.isEmpty && lines.allSatisfy { $0.choice != nil }
    }

    var choices: [MealPhotoChoice] {
        canConfirm ? lines.compactMap(\.choice) : []
    }

    // Énergie des lignes dont l'aliment est choisi, comme l'API (pour 100 g × grammes / 100).
    var chosenKcal: Decimal {
        lines.compactMap { line in
            guard let food = line.chosenFood, let grams = line.grams, line.hasValidGrams else { return nil }
            return food.per100g.line(grams: grams)
        }.total.kcal
    }

    // Lancées par `.task(id:)` de la vue : une autre photo, « Annuler » ou « Fermer » annulent la tâche.
    // La photo ne vit que dans `read(_:)` : elle est relâchée avant la recherche des aliments (RG28).
    func analyze(_ item: PhotosPickerItem) async {
        phase = .analyzing
        let data = try? await item.loadTransferable(type: Data.self)
        await analyze(data)
    }

    // Photo prise avec l'appareil photo : encodée en JPEG en mémoire, jamais enregistrée, puis le même chemin.
    func analyze(_ photo: UIImage) async {
        phase = .analyzing
        await analyze(photo.jpegData(compressionQuality: 0.9))
    }

    private func analyze(_ data: Data?) async {
        do {
            let analysis = try await read(data)
            await show(analysis)
        } catch {
            image = nil
            // Analyse annulée entre-temps (« Annuler », « Fermer ») : l'écran est déjà revenu au choix.
            if phase == .analyzing { phase = .failed }
        }
    }

    private func read(_ data: Data?) async throws -> MealPhotoAnalysis {
        guard let data, let prepared = await analyzer.prepare(data) else { throw MealPhotoAnalysisFailed() }
        image = prepared
        let analysis = try await analyzer.analyze(prepared)
        image = nil
        // « Annuler » pendant l'analyse : le modèle peut finir quand même, on jette alors sa réponse.
        try Task.checkCancellation()
        return analysis
    }

    // Une ligne par aliment vu, sans aliment présélectionné, puis les premiers résultats de la recherche pour chacune.
    func show(_ analysis: MealPhotoAnalysis) async {
        lines = Array(Self.lines(from: analysis).prefix(maximumLineCount))
        guard !lines.isEmpty else {
            phase = .failed
            return
        }
        let dish = analysis.dish.trimmingCharacters(in: .whitespacesAndNewlines)
        self.dish = dish.isEmpty ? nil : dish
        phase = .proposal
        for line in lines {
            // Les noms vus sont en français : on les cherche en français, quelle que soit la langue de l'app.
            await search(line: line.id, texts: Self.searchTexts(for: line.seenName), language: .fr, count: Self.candidateCount)
        }
    }

    // « Annuler », « Reprendre une photo » ou « Choisir une autre photo » : retour au choix, rien n'est gardé.
    func restart() {
        phase = .choosing
        image = nil
        dish = nil
        lines = []
    }

    func removeLine(id: UUID) {
        lines.removeAll { $0.id == id }
    }

    // « Chercher » dans une ligne : la recherche de l'app pour le texte saisi (2 à 100 caractères), dans sa langue.
    func searchAgain(forLine id: UUID) async {
        guard let line = lines.first(where: { $0.id == id }) else { return }
        let text = String(line.searchText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(FoodSearchViewModel.maximumLength))
        guard text.count >= FoodSearchViewModel.minimumLength else { return }
        await search(line: id, texts: [text], language: .app, count: Self.searchResultCount)
    }

    // La ligne passe en recherche : l'aliment choisi avant est oublié, rien n'est présélectionné.
    private func search(line id: UUID, texts: [String], language: FoodSearchLanguage, count: Int) async {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[index].searchedText = texts.first ?? lines[index].seenName
        lines[index].chosenFoodID = nil
        lines[index].candidates = .loading
        var result: LoadState<[FoodSummary]> = .loaded([])
        do {
            // Le nom entier d'abord, puis son premier mot s'il ne donne rien.
            for text in texts {
                let page = try await foodService.searchFoods(FoodSearchQuery(text: text, language: language, page: 1, per: count))
                if !page.items.isEmpty {
                    result = .loaded(page.items)
                    break
                }
            }
        } catch let error as AppError {
            if session.handle(error) { return }
            result = .failed(error)
        } catch {
            return
        }
        // La ligne a pu être retirée pendant la recherche : on la retrouve par son id.
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[index].candidates = result
    }

    // Textes cherchés pour un nom vu : le nom entier, puis son premier mot d'au moins 3 lettres s'il en a plusieurs
    // (« tomate cerise » → « tomate »).
    static func searchTexts(for name: String) -> [String] {
        let trimmed = String(name.prefix(FoodSearchViewModel.maximumLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= FoodSearchViewModel.minimumLength else { return [] }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace || $0 == "'" || $0 == "’" || $0 == "-" })
        guard words.count > 1, let first = words.first(where: { $0.count >= 3 }) else { return [trimmed] }
        return [trimmed, String(first)]
    }

    // Lignes proposées : noms non vides, grammes estimés bornés à 0…5 000 g, champ prérempli entre 1 et 5 000 g.
    static func lines(from analysis: MealPhotoAnalysis) -> [MealPhotoLine] {
        analysis.items.compactMap { item in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let estimate = Decimal(min(max(item.estimatedG, 0), 5000))
            let grams = min(max(estimate, MealEditorViewModel.gramsRange.lowerBound), MealEditorViewModel.gramsRange.upperBound)
            let text = NutritionFormat.gramsField(grams)
            return MealPhotoLine(seenName: name, estimatedG: estimate, gramsText: text, searchText: name, searchedText: name)
        }
    }
}
