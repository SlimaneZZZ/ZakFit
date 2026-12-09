import Foundation
import Observation

// Saisie de la quantité dans la fiche : en grammes, ou en unités de l'aliment (RG20).
enum FoodQuantityMode: Hashable, Sendable {
    case grams
    case units
}

// Fiche d'un aliment (UC12, UC14, Figma Food detail 24:506) : lecture de GET /appios/foods/{id}, quantité en grammes
// ou en unités, valeurs pour cette quantité (comme l'API), puces d'allergènes et de compatibilité.
// Sert à ajouter un aliment au repas, ou à modifier la quantité d'une ligne de l'éditeur.
@MainActor
@Observable
final class FoodDetailViewModel: Identifiable {
    // Pas des boutons − et + en grammes.
    static let gramsStep: Decimal = 10
    static let maximumUnitCount = Decimal(string: "9999.99")!

    let foodID: UUID
    // Nom et illustration connus avant la lecture de la fiche (résultat de recherche ou ligne du repas).
    let previewName: LocalizedName
    let previewCiqualCode: String?
    // true : modification d'une ligne du repas (« Enregistrer », « Retirer du repas »).
    let isEditingLine: Bool

    private(set) var state: LoadState<FoodDetail> = .idle
    private(set) var mode: FoodQuantityMode
    // Champ des grammes (virgule ou point), sans séparateur de milliers, 2 décimales au plus (comme l'API).
    var gramsText: String {
        didSet {
            let limited = NutritionFormat.limitingGramsDecimals(gramsText)
            if limited != gramsText { gramsText = limited }
        }
    }
    private(set) var unitCount: Decimal
    private(set) var portionID: UUID?
    // Suppression d'un aliment personnalisé depuis sa fiche (RG22) : résultat ou échec.
    private(set) var isDeleting = false
    private(set) var deletionOutcome: FoodDeletionOutcome?
    // Résultat de la suppression réussie, gardé après la fermeture de l'alerte : la fiche ne propose plus de supprimer
    // un aliment déjà supprimé ou archivé (relecture m4).
    private(set) var completedDeletion: FoodDeletionOutcome?
    private(set) var deletionError: AppError?

    @ObservationIgnored private let repository: any FoodRepository
    @ObservationIgnored private let session: SessionStore
    // Quantité de départ choisie par l'appelant : sans elle, la première unité de l'aliment est proposée.
    @ObservationIgnored private let initialQuantity: LineQuantity?
    // Grammes de la ligne modifiée : la référence si son unité n'existe plus.
    @ObservationIgnored private let initialGrams: Decimal?
    // Format du champ des grammes (séparateur décimal de la langue et de la région).
    @ObservationIgnored private let locale: Locale

    init(
        foodID: UUID,
        name: LocalizedName,
        ciqualCode: String?,
        repository: any FoodRepository,
        session: SessionStore,
        initialQuantity: LineQuantity? = nil,
        initialGrams: Decimal? = nil,
        locale: Locale = .autoupdatingCurrent
    ) {
        self.foodID = foodID
        previewName = name
        previewCiqualCode = ciqualCode
        self.repository = repository
        self.session = session
        self.initialQuantity = initialQuantity
        self.initialGrams = initialGrams
        self.locale = locale
        isEditingLine = initialQuantity != nil
        switch initialQuantity {
        case .grams(let grams):
            mode = .grams
            gramsText = NutritionFormat.gramsField(grams, locale: locale)
            unitCount = 1
        case .units(let portionID, let count):
            mode = .units
            gramsText = ""
            unitCount = count
            self.portionID = portionID
        case nil:
            mode = .grams
            gramsText = NutritionFormat.gramsField(100, locale: locale)
            unitCount = 1
        }
    }

    var food: FoodDetail? {
        guard case .loaded(let food) = state else { return nil }
        return food
    }

    var portions: [FoodPortion] { food?.portions ?? [] }

    var selectedPortion: FoodPortion? {
        portions.first { $0.id == portionID } ?? portions.first
    }

    func load() async {
        if food == nil { state = .loading }
        let generation = session.generation
        do {
            let food = try await repository.food(id: foodID)
            guard generation == session.generation else { return }
            state = .loaded(food)
            applyDefaultQuantity(for: food)
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                state = .failed(error)
            }
        } catch {
            // Tâche annulée (fiche fermée).
        }
    }

    // Unité inconnue de l'aliment : retour aux grammes. Nouvel ajout d'un aliment qui a des unités : 1 unité (Figma).
    private func applyDefaultQuantity(for food: FoodDetail) {
        if case .units(let id, _) = initialQuantity {
            guard !food.portions.contains(where: { $0.id == id }) else { return }
            // Unité supprimée ou changée depuis : les grammes de la ligne restent la référence.
            mode = .grams
            gramsText = initialGrams.map { NutritionFormat.gramsField($0, locale: locale) } ?? ""
            return
        }
        if initialQuantity == nil, let first = food.portions.first {
            mode = .units
            portionID = first.id
            unitCount = 1
        }
    }

    // Grammes de la quantité saisie, s'ils sont entre 1 et 5 000 (RG24) ; nil sinon.
    // En grammes, la valeur est arrondie à 2 décimales comme le fait l'API avant le calcul.
    var grams: Decimal? {
        let value: Decimal?
        switch mode {
        case .grams:
            value = NutritionFormat.decimal(from: gramsText)?.rounded(scale: NutritionFormat.gramsFractionDigits)
        case .units:
            value = selectedPortion.map { $0.grams * unitCount }
        }
        guard let value, MealEditorViewModel.gramsRange.contains(value) else { return nil }
        return value
    }

    // La saisie envoyée à l'API : grammes, ou unité + nombre (l'API calcule les grammes).
    var quantity: LineQuantity? {
        guard food != nil, grams != nil else { return nil }
        switch mode {
        case .grams:
            return grams.map(LineQuantity.grams)
        case .units:
            guard let portion = selectedPortion, unitCount > 0, unitCount <= Self.maximumUnitCount else { return nil }
            return .units(portionID: portion.id, count: unitCount)
        }
    }

    // Valeurs pour la quantité, comme l'API : valeur pour 100 g × grammes / 100, arrondie à 2 décimales.
    var totals: NutritionTotals? {
        guard let food, let grams else { return nil }
        return food.per100g.line(grams: grams)
    }

    func setMode(_ newMode: FoodQuantityMode) {
        guard newMode != mode else { return }
        if newMode == .units {
            guard let portion = selectedPortion else { return }
            portionID = portion.id
            // Les grammes déjà saisis deviennent le nombre d'unités le plus proche, au moins 1.
            if let grams, portion.grams > 0 {
                unitCount = max(1, (grams / portion.grams).rounded(scale: 0))
            }
        } else if let grams {
            gramsText = NutritionFormat.gramsField(grams, locale: locale)
        }
        mode = newMode
    }

    func selectPortion(id: UUID) {
        guard portions.contains(where: { $0.id == id }) else { return }
        portionID = id
    }

    // − et + : 10 g, ou 1 unité. Jamais sous 1 g (ou 1 unité), jamais au-delà de 5 000 g.
    var canDecrement: Bool {
        switch mode {
        case .grams:
            guard let value = NutritionFormat.decimal(from: gramsText) else { return false }
            return value > MealEditorViewModel.gramsRange.lowerBound
        case .units:
            return unitCount > 1
        }
    }

    var canIncrement: Bool {
        switch mode {
        case .grams:
            guard let value = NutritionFormat.decimal(from: gramsText) else { return true }
            return value < MealEditorViewModel.gramsRange.upperBound
        case .units:
            guard let portion = selectedPortion else { return false }
            let next = unitCount + 1
            return next <= Self.maximumUnitCount && portion.grams * next <= MealEditorViewModel.gramsRange.upperBound
        }
    }

    func increment() {
        guard canIncrement else { return }
        switch mode {
        case .grams:
            let value = NutritionFormat.decimal(from: gramsText) ?? 0
            let next = min(MealEditorViewModel.gramsRange.upperBound, Self.stepped(value, up: true))
            gramsText = NutritionFormat.gramsField(next, locale: locale)
        case .units:
            unitCount += 1
        }
    }

    func decrement() {
        guard canDecrement else { return }
        switch mode {
        case .grams:
            let value = NutritionFormat.decimal(from: gramsText) ?? 0
            let next = max(MealEditorViewModel.gramsRange.lowerBound, Self.stepped(value, up: false))
            gramsText = NutritionFormat.gramsField(next, locale: locale)
        case .units:
            unitCount = max(1, unitCount - 1)
        }
    }

    // Prochain multiple de 10 g dans le sens demandé (52 → 60 ou 50).
    private static func stepped(_ value: Decimal, up: Bool) -> Decimal {
        let tens = value / gramsStep
        var rounded = Decimal()
        var source = tens
        NSDecimalRound(&rounded, &source, 0, up ? .up : .down)
        if (rounded - tens).isZero { rounded += up ? 1 : -1 }
        return rounded * gramsStep
    }

    // Seul un aliment personnalisé se supprime depuis l'app (un aliment de base répondrait 403 : aucun bouton).
    // Pas depuis la fiche d'une ligne du repas en cours : on la retire du repas.
    var canDelete: Bool {
        guard let food else { return false }
        return food.isCustom && !food.isArchived && !isEditingLine && completedDeletion == nil
    }

    // DELETE /appios/foods/{id}, après la confirmation de l'écran : supprimé, ou archivé s'il sert déjà (RG22).
    func deleteFood() async {
        guard canDelete, !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }
        deletionError = nil
        let generation = session.generation
        do {
            let outcome = try await repository.deleteFood(id: foodID)
            guard generation == session.generation else { return }
            completedDeletion = outcome
            deletionOutcome = outcome
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                deletionError = error
            }
        } catch {
            // Tâche annulée.
        }
    }

    // L'alerte du résultat est fermée (« OK » ou fermeture par le système) : elle ne revient pas, et un second « OK »
    // ne peut plus rappeler la sortie de la fiche (relecture M6).
    func acknowledgeDeletion() {
        deletionOutcome = nil
    }

    // Puces : allergènes de l'aliment (en alerte s'ils sont dans le profil), autres conflits, puis avis (RG21).
    // Aucune puce « Végétarien » déduite.
    var chips: [AllergenChipItem] {
        guard let food else { return [] }
        let compatibility = food.compatibility
        let conflictCodes = Set(compatibility.conflicts.filter { $0.kind == .allergen }.map(\.code))
        var items = food.allergens.map { allergen in
            conflictCodes.contains(allergen.code)
                ? CompatibilityBadge.allergen(code: allergen.code).chip
                : AllergenChipItem(text: AllergenLabel.text(code: allergen.code, name: allergen.name), kind: .allergen)
        }
        let listed = Set(food.allergens.map(\.code))
        for badge in CompatibilityBadge.badges(for: compatibility) {
            if case .allergen(let code) = badge, listed.contains(code) { continue }
            items.append(badge.chip)
        }
        var seen = Set<AllergenChipItem>()
        return items.filter { seen.insert($0).inserted }
    }
}

// Identité de l'objet : la fiche poussée dans la pile de l'éditeur.
extension FoodDetailViewModel: Hashable {
    nonisolated static func == (lhs: FoodDetailViewModel, rhs: FoodDetailViewModel) -> Bool {
        lhs === rhs
    }

    nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}
