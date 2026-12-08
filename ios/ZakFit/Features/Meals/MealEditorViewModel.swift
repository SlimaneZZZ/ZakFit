import Foundation
import Observation

// Ligne du brouillon d'un repas, en grammes ou en unités (RG20).
// Ligne nouvelle : valeurs provisoires à partir des valeurs pour 100 g ; l'API recalcule à l'enregistrement (RG24).
// Ligne d'un repas enregistré : tant que sa saisie ne change pas, elle garde les valeurs figées par l'API (RG25).
struct MealEditorLine: Equatable, Identifiable, Sendable {
    // Identifiant local du brouillon, jamais envoyé.
    let id: UUID
    // Identifiant de la ligne enregistrée (modification d'un repas), renvoyé dans le PUT ; nil pour une ligne ajoutée.
    let savedLineID: UUID?
    let foodID: UUID
    let ciqualCode: String?
    let name: LocalizedName
    // Valeurs pour 100 g, connues après la lecture de la fiche ; nil pour une ligne enregistrée jamais modifiée.
    var per100g: NutritionTotals?
    var quantity: LineQuantity
    // Grammes de la saisie (unités × poids de l'unité pour une ligne en unités).
    var grams: Decimal
    // Libellé de l'unité, gardé pour l'affichage (« 2 × tranche… · 64 g »).
    var portionLabel: LocalizedName?
    // Saisie et valeurs figées de la ligne enregistrée.
    let savedQuantity: LineQuantity?
    let savedValues: NutritionTotals?

    // Ligne ajoutée depuis la fiche, en grammes ou en unités.
    init?(food: FoodDetail, quantity: LineQuantity) {
        guard let grams = MealEditorLine.grams(of: quantity, in: food) else { return nil }
        id = UUID()
        savedLineID = nil
        foodID = food.id
        ciqualCode = food.ciqualCode
        name = food.name
        per100g = food.per100g
        self.quantity = quantity
        self.grams = grams
        portionLabel = MealEditorLine.portionLabel(of: quantity, in: food)
        savedQuantity = nil
        savedValues = nil
    }

    // Ligne d'un repas enregistré, avec ses valeurs figées.
    init(saved line: MealLine) {
        id = UUID()
        savedLineID = line.id
        foodID = line.foodID
        ciqualCode = line.ciqualCode
        name = line.foodName
        per100g = nil
        quantity = line.quantity
        grams = line.quantityG
        portionLabel = line.portion?.label
        savedQuantity = line.quantity
        savedValues = line.values
    }

    // Ligne d'un favori (RG27) : ligne nouvelle (sans id), aux valeurs actuelles tant que sa saisie ne change pas.
    init(favorite line: FavoriteMealLine) {
        id = UUID()
        savedLineID = nil
        foodID = line.foodID
        ciqualCode = line.ciqualCode
        name = line.foodName
        per100g = nil
        quantity = line.quantity
        grams = line.quantityG
        portionLabel = line.portion?.label
        savedQuantity = line.quantity
        savedValues = line.currentValues
    }

    // Saisie inchangée : valeurs figées (RG25). Sinon, comme l'API : valeur pour 100 g × grammes / 100, arrondie.
    var values: NutritionTotals {
        if let savedValues, let savedQuantity, quantity.hasSameValue(as: savedQuantity) { return savedValues }
        return per100g?.line(grams: grams) ?? savedValues ?? .zero
    }

    // La saisie envoyée : avec l'id d'une ligne enregistrée, sans id pour une ligne ajoutée.
    var input: MealLineInput { MealLineInput(id: savedLineID, foodID: foodID, quantity: quantity) }

    var unitCount: Decimal? {
        if case .units(_, let count) = quantity { return count }
        return nil
    }

    // Grammes d'une saisie : unités × poids de l'unité, ou les grammes arrondis à 2 décimales comme l'API.
    // nil si l'unité n'est pas celle de l'aliment.
    static func grams(of quantity: LineQuantity, in food: FoodDetail) -> Decimal? {
        switch quantity {
        case .grams(let grams):
            return grams.rounded(scale: NutritionFormat.gramsFractionDigits)
        case .units(let portionID, let count):
            return food.portions.first { $0.id == portionID }.map { $0.grams * count }
        }
    }

    private static func portionLabel(of quantity: LineQuantity, in food: FoodDetail) -> LocalizedName? {
        guard case .units(let portionID, _) = quantity else { return nil }
        return food.portions.first { $0.id == portionID }?.label
    }

    // Nouvelle saisie pour cette ligne, à partir de la fiche : valeurs pour 100 g et unité à jour.
    mutating func update(quantity: LineQuantity, food: FoodDetail) -> Bool {
        guard food.id == foodID, let grams = MealEditorLine.grams(of: quantity, in: food) else { return false }
        per100g = food.per100g
        // Même valeur que la saisie enregistrée : la ligne reste identique, et le PUT la renvoie telle quelle (RG25).
        if let savedQuantity, quantity.hasSameValue(as: savedQuantity) {
            self.quantity = savedQuantity
        } else {
            self.quantity = quantity
        }
        self.grams = grams
        portionLabel = MealEditorLine.portionLabel(of: quantity, in: food)
        return true
    }
}

extension LineQuantity {
    // Même saisie, comparée par valeur : deux Decimal égaux peuvent avoir des représentations différentes.
    func hasSameValue(as other: LineQuantity) -> Bool {
        switch (self, other) {
        case (.grams(let lhs), .grams(let rhs)):
            (lhs - rhs).isZero
        case (.units(let lhsPortion, let lhsCount), .units(let rhsPortion, let rhsCount)):
            lhsPortion == rhsPortion && (lhsCount - rhsCount).isZero
        default:
            false
        }
    }
}

// Éditeur d'un repas (UC14, UC17), présenté en feuille : type, jour, lignes en grammes ou en unités, totaux en direct,
// création (POST) ou modification d'un repas enregistré (PUT avec la liste complète et les id gardés).
// Le brouillon reste en mémoire (Q8) ; rien n'est envoyé avant « Enregistrer ».
@MainActor
@Observable
final class MealEditorViewModel: Identifiable {
    // Bornes d'une ligne en grammes et du nombre de lignes (RG24), contrôlées avant l'envoi.
    static let gramsRange: ClosedRange<Decimal> = 1...5000
    static let maximumLineCount = 50
    static let maximumUnitCount = Decimal(string: "9999.99")!

    enum Mode: Equatable, Sendable {
        case create
        // Modification du repas enregistré `mealID` (PUT).
        case edit(mealID: UUID)
    }

    let mode: Mode
    // Origine envoyée à la création (RG28) : `favorite` pour un repas parti d'un favori.
    let origin: MealOrigin
    // Aliments archivés d'un favori, retirés du brouillon avant l'envoi (l'API répondrait 409) : signalés à l'écran.
    let removedArchivedFoods: [LocalizedName]
    // Aliments personnalisés supprimés (ou archivés) depuis leur fiche pendant la saisie : leurs lignes nouvelles
    // sont retirées du brouillon (l'API répondrait 404 ou 409), et signalées à l'écran.
    private(set) var removedDeletedFoods: [LocalizedName] = []
    var mealType: MealType
    private(set) var eatenOn: LocalDate
    private(set) var lines: [MealEditorLine] = []
    private(set) var isSaving = false
    private(set) var error: AppError?

    @ObservationIgnored private let mealRepository: any MealRepository
    @ObservationIgnored private let foodRepository: any FoodRepository
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let onSaved: @MainActor (Meal) async -> Void
    @ObservationIgnored private let locale: Locale
    // Saisie de départ : « Fermer » demande une confirmation si le brouillon s'en écarte.
    @ObservationIgnored private let initialDraft: MealDraft

    init(
        mealType: MealType,
        eatenOn: LocalDate,
        mealRepository: any MealRepository,
        foodRepository: any FoodRepository,
        clock: any Clock,
        session: SessionStore,
        locale: Locale = .autoupdatingCurrent,
        onSaved: @escaping @MainActor (Meal) async -> Void = { _ in }
    ) {
        mode = .create
        origin = .manual
        removedArchivedFoods = []
        let day = min(eatenOn, LocalDate(clock.now(), in: session.profileTimeZone))
        self.mealType = mealType
        self.mealRepository = mealRepository
        self.foodRepository = foodRepository
        self.clock = clock
        self.session = session
        self.locale = locale
        self.onSaved = onSaved
        self.eatenOn = day
        initialDraft = MealDraft(mealType: mealType, eatenOn: day, lines: [])
    }

    // Modification d'un repas enregistré : type, jour et lignes repris, valeurs figées gardées.
    init(
        meal: Meal,
        mealRepository: any MealRepository,
        foodRepository: any FoodRepository,
        clock: any Clock,
        session: SessionStore,
        locale: Locale = .autoupdatingCurrent,
        onSaved: @escaping @MainActor (Meal) async -> Void = { _ in }
    ) {
        mode = .edit(mealID: meal.id)
        origin = meal.origin
        removedArchivedFoods = []
        let savedLines = meal.lines.map(MealEditorLine.init(saved:))
        mealType = meal.mealType
        eatenOn = meal.eatenOn
        lines = savedLines
        self.mealRepository = mealRepository
        self.foodRepository = foodRepository
        self.clock = clock
        self.session = session
        self.locale = locale
        self.onSaved = onSaved
        initialDraft = MealDraft(mealType: meal.mealType, eatenOn: meal.eatenOn, lines: savedLines.map(\.input))
    }

    // Nouveau repas parti d'un favori (UC15) : lignes et quantités du favori, aux valeurs actuelles (RG27).
    // Les lignes d'aliments archivés sont retirées et signalées. Enregistré par POST avec `origin = favorite`.
    init(
        favorite: FavoriteMeal,
        mealType: MealType,
        eatenOn: LocalDate,
        mealRepository: any MealRepository,
        foodRepository: any FoodRepository,
        clock: any Clock,
        session: SessionStore,
        locale: Locale = .autoupdatingCurrent,
        onSaved: @escaping @MainActor (Meal) async -> Void = { _ in }
    ) {
        mode = .create
        origin = .favorite
        let kept = favorite.lines.filter { !$0.foodIsArchived }.prefix(Self.maximumLineCount)
        removedArchivedFoods = favorite.lines.filter(\.foodIsArchived).map(\.foodName)
        let day = min(eatenOn, LocalDate(clock.now(), in: session.profileTimeZone))
        let lines = kept.map(MealEditorLine.init(favorite:))
        self.mealType = mealType
        self.eatenOn = day
        self.lines = lines
        self.mealRepository = mealRepository
        self.foodRepository = foodRepository
        self.clock = clock
        self.session = session
        self.locale = locale
        self.onSaved = onSaved
        // Le favori prérempli n'est pas une saisie : le fermer sans changement ne demande rien.
        initialDraft = MealDraft(mealType: mealType, eatenOn: day, lines: lines.map(\.input))
    }

    var isEditingMeal: Bool { mode != .create }

    // Le brouillon s'écarte de la saisie de départ (type, jour ou aliments) : le fermer demande une confirmation.
    var hasChanges: Bool { draft != initialDraft }

    // Le jour du profil (RG38) : le dernier jour qu'un repas peut porter (RG23).
    var today: LocalDate { LocalDate(clock.now(), in: session.profileTimeZone) }

    // Totaux du repas, sommes des lignes arrondies (RG26) : les mêmes valeurs que l'API.
    var totals: NutritionTotals { lines.map(\.values).total }

    var canAddLine: Bool { lines.count < Self.maximumLineCount }

    var canSave: Bool {
        !isSaving && !lines.isEmpty && lines.count <= Self.maximumLineCount && eatenOn <= today
            && lines.allSatisfy(Self.isValid)
    }

    private static func isValid(_ line: MealEditorLine) -> Bool {
        guard gramsRange.contains(line.grams) else { return false }
        if let count = line.unitCount { return count > 0 && count <= maximumUnitCount }
        return true
    }

    // Aujourd'hui ou un jour passé : un jour futur devient aujourd'hui.
    func setDay(_ day: LocalDate) {
        eatenOn = min(day, today)
    }

    // Ajoute un aliment depuis sa fiche, en grammes ou en unités. Quantité hors bornes ou repas plein : rien n'est ajouté.
    @discardableResult
    func addLine(food: FoodDetail, quantity: LineQuantity) -> Bool {
        guard canAddLine, let line = MealEditorLine(food: food, quantity: quantity), Self.isValid(line) else { return false }
        lines.append(line)
        error = nil
        return true
    }

    // Nouvelle quantité d'une ligne, depuis la fiche de son aliment (qui donne les valeurs pour 100 g à jour).
    @discardableResult
    func setQuantity(_ quantity: LineQuantity, forLine id: UUID, food: FoodDetail) -> Bool {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return false }
        var line = lines[index]
        guard line.update(quantity: quantity, food: food), Self.isValid(line) else { return false }
        lines[index] = line
        error = nil
        return true
    }

    func removeLine(id: UUID) {
        lines.removeAll { $0.id == id }
    }

    // L'aliment `foodID` vient d'être supprimé depuis sa fiche (DELETE /appios/foods, `outcome` deleted ou archived).
    // Ses lignes ajoutées pendant cette saisie sont retirées : supprimé, il répondrait 404 ; archivé, 409.
    // Les lignes déjà enregistrées d'un repas modifié restent : l'API garde une ligne existante d'un aliment archivé (RG22).
    func foodWasDeleted(id foodID: UUID, name: LocalizedName) {
        let count = lines.count
        lines.removeAll { $0.foodID == foodID && $0.savedLineID == nil }
        guard lines.count < count else { return }
        if !removedDeletedFoods.contains(name) { removedDeletedFoods.append(name) }
        error = nil
    }

    // Saisie envoyée à l'API : type, jour et lignes (avec leur id si elles sont enregistrées), sans valeur nutritionnelle.
    var draft: MealDraft {
        MealDraft(mealType: mealType, eatenOn: eatenOn, lines: lines.map(\.input))
    }

    // Recherche d'un aliment pour ce repas.
    func makeFoodSearch() -> FoodSearchViewModel {
        FoodSearchViewModel(repository: foodRepository, session: session)
    }

    // Fiche d'un résultat de recherche, pour l'ajouter.
    func makeFoodDetail(for food: FoodSummary) -> FoodDetailViewModel {
        FoodDetailViewModel(
            foodID: food.id, name: food.name, ciqualCode: food.ciqualCode,
            repository: foodRepository, session: session, locale: locale
        )
    }

    // Fiche d'un aliment personnalisé qui vient d'être créé, pour l'ajouter au repas.
    func makeFoodDetail(for food: FoodDetail) -> FoodDetailViewModel {
        FoodDetailViewModel(
            foodID: food.id, name: food.name, ciqualCode: food.ciqualCode,
            repository: foodRepository, session: session, locale: locale
        )
    }

    // Formulaire d'un aliment personnalisé (UC13), ouvert depuis la recherche.
    func makeCustomFoodForm() -> CustomFoodFormViewModel {
        CustomFoodFormViewModel(repository: foodRepository, session: session)
    }

    // Fiche d'une ligne du brouillon, pour modifier sa quantité.
    func makeFoodDetail(for line: MealEditorLine) -> FoodDetailViewModel {
        FoodDetailViewModel(
            foodID: line.foodID,
            name: line.name,
            ciqualCode: line.ciqualCode,
            repository: foodRepository,
            session: session,
            initialQuantity: line.quantity,
            initialGrams: line.grams,
            locale: locale
        )
    }

    // POST (nouveau repas) ou PUT (repas modifié). Renvoie true si le repas est enregistré et la journée rechargée.
    func save() async -> Bool {
        if eatenOn > today { eatenOn = today }
        guard canSave else { return false }
        isSaving = true
        defer { isSaving = false }
        error = nil
        let generation = session.generation
        do {
            let meal: Meal
            switch mode {
            case .create:
                meal = try await mealRepository.createMeal(draft, origin: origin)
            case .edit(let mealID):
                meal = try await mealRepository.updateMeal(id: mealID, with: draft)
            }
            guard generation == session.generation else { return false }
            await onSaved(meal)
            return true
        } catch let error as AppError {
            guard generation == session.generation else { return false }
            if !session.handle(error, from: generation) {
                self.error = error
            }
            return false
        } catch {
            // Tâche annulée : rien à afficher.
            return false
        }
    }
}
