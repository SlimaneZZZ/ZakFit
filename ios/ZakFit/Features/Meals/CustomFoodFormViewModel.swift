import Foundation
import Observation

// Champs du formulaire d'aliment personnalisé, pour le focus et les messages.
enum CustomFoodField: Hashable, Sendable {
    case name
    case kcal
    case protein
    case carbs
    case fat
    case fiber
    case alcohol
    case portionLabel
    case portionGrams
}

// Contrôle RG18 affiché sous les valeurs (texte de Figma Custom food 26:389) : énergie calculée face à l'énergie saisie.
struct EnergyCheck: Equatable, Sendable {
    let declared: Decimal
    let computed: Decimal
    let tolerance: Decimal
    let includesFiber: Bool
    let includesAlcohol: Bool
    let isConsistent: Bool
}

// Formulaire d'un aliment personnalisé (UC13, Figma Custom food 26:389). Les contrôles se font en direct, avec les
// bornes exactes de l'API (FoodService.apply) : un aliment incohérent est refusé avant l'envoi, avec l'explication.
// Si l'API refuse quand même (400), sa raison s'affiche telle quelle.
@MainActor
@Observable
final class CustomFoodFormViewModel {
    var name = ""
    var kcalText = ""
    var proteinText = ""
    var carbsText = ""
    var fatText = ""
    var fiberText = ""
    var alcoholText = ""
    var foodGroupID: UUID?
    var allergenIDs: Set<UUID> = []
    var portionLabel = ""
    var portionGramsText = ""
    // Étiquettes (RG21) : porc ⇒ viande ⇒ produit animal. Les réglages passent par setMeat, setPork, setAnimalProduct.
    private(set) var containsMeat = false
    private(set) var containsPork = false
    private(set) var containsAnimalProduct = false
    // Choix de l'utilisateur ; l'étiquette est forcée dès 0,5 g d'alcool pour 100 g (voir containsAlcohol).
    var alcoholLabelChosen = false

    private(set) var allergens: LoadState<[Allergen]> = .idle
    private(set) var groups: [FoodGroup] = []
    private(set) var isSaving = false
    // Refus de l'envoi : la raison de l'API (400), ou le message d'une autre erreur.
    private(set) var submitError: LocalizedStringResource?

    @ObservationIgnored private let repository: any FoodRepository
    @ObservationIgnored private let session: SessionStore
    // Langue de l'interface : la raison française d'un 400 ne s'affiche qu'en français.
    @ObservationIgnored private let languageCode: String

    init(
        repository: any FoodRepository,
        session: SessionStore,
        languageCode: String = Bundle.main.preferredLocalizations.first ?? "fr"
    ) {
        self.repository = repository
        self.session = session
        self.languageCode = languageCode
    }

    // Allergènes (libellés courts du catalogue) et groupes, lus une fois à l'ouverture.
    func loadReferences() async {
        if case .loaded = allergens { return }
        allergens = .loading
        let generation = session.generation
        do {
            async let groups = repository.foodGroups()
            let list = try await repository.allergens()
            guard generation == session.generation else { return }
            allergens = .loaded(list.sorted { AllergenLabel.text(code: $0.code, name: $0.name).localizedStandardCompare(AllergenLabel.text(code: $1.code, name: $1.name)) == .orderedAscending })
            // Les groupes sont facultatifs : leur échec laisse « Aucun » seulement.
            self.groups = (try? await groups) ?? []
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                allergens = .failed(error)
            }
        } catch {
            // Tâche annulée.
        }
    }

    // Étiquettes en cascade : cocher le porc coche la viande et le produit animal ; décocher le produit animal décoche
    // la viande et le porc. Les étiquettes restent ainsi toujours cohérentes, comme l'exige l'API.
    func setPork(_ on: Bool) {
        containsPork = on
        if on {
            containsMeat = true
            containsAnimalProduct = true
        }
    }

    func setMeat(_ on: Bool) {
        containsMeat = on
        if on {
            containsAnimalProduct = true
        } else {
            containsPork = false
        }
    }

    func setAnimalProduct(_ on: Bool) {
        containsAnimalProduct = on
        if !on {
            containsMeat = false
            containsPork = false
        }
    }

    // L'alcool déclaré impose l'étiquette (FoodsError.alcoholWithoutLabel) : l'interrupteur est alors verrouillé.
    var alcoholLabelRequired: Bool {
        guard let alcohol = optionalValue(alcoholText), let alcohol else { return false }
        return CustomFoodRules.alcoholRequiresLabel(alcohol)
    }

    var containsAlcohol: Bool { alcoholLabelChosen || alcoholLabelRequired }

    // Allergènes choisis, dans l'ordre de la liste, pour la rangée « Allergènes ».
    var selectedAllergens: [Allergen] {
        guard case .loaded(let list) = allergens else { return [] }
        return list.filter { allergenIDs.contains($0.id) }
    }

    func toggleAllergen(_ id: UUID) {
        if allergenIDs.contains(id) {
            allergenIDs.remove(id)
        } else {
            allergenIDs.insert(id)
        }
    }

    // Valeurs lues dans les champs : nil si le champ est vide ou n'est pas un nombre.
    var kcal: Decimal? { NutritionFormat.decimal(from: kcalText) }
    var protein: Decimal? { NutritionFormat.decimal(from: proteinText) }
    var carbs: Decimal? { NutritionFormat.decimal(from: carbsText) }
    var fat: Decimal? { NutritionFormat.decimal(from: fatText) }

    // Champ facultatif : .some(nil) s'il est vide, nil s'il n'est pas un nombre.
    private func optionalValue(_ text: String) -> Decimal?? {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return .some(nil) }
        guard let value = NutritionFormat.decimal(from: text) else { return nil }
        return .some(value)
    }

    private var fiber: Decimal?? { optionalValue(fiberText) }
    private var alcohol: Decimal?? { optionalValue(alcoholText) }

    // Message sous un champ. Un champ obligatoire vide n'a pas de message : « Créer » reste seulement désactivé.
    func problem(for field: CustomFoodField) -> LocalizedStringResource? {
        switch field {
        case .name:
            let count = name.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
            return count > CustomFoodRules.nameLength.upperBound ? Self.tooLong(CustomFoodRules.nameLength.upperBound) : nil
        case .kcal:
            return rangeProblem(kcalText, range: CustomFoodRules.kcalRange, message: Self.kcalRangeMessage)
        case .protein:
            return rangeProblem(proteinText, range: CustomFoodRules.gramsRange, message: Self.gramsRangeMessage)
        case .carbs:
            return rangeProblem(carbsText, range: CustomFoodRules.gramsRange, message: Self.gramsRangeMessage)
        case .fat:
            return rangeProblem(fatText, range: CustomFoodRules.gramsRange, message: Self.gramsRangeMessage)
        case .fiber:
            return rangeProblem(fiberText, range: CustomFoodRules.gramsRange, message: Self.gramsRangeMessage)
        case .alcohol:
            return rangeProblem(alcoholText, range: CustomFoodRules.gramsRange, message: Self.gramsRangeMessage)
        case .portionLabel:
            let count = portionLabel.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
            if count > CustomFoodRules.portionLabelLength.upperBound { return Self.tooLong(CustomFoodRules.portionLabelLength.upperBound) }
            if count == 0, !portionGramsText.trimmingCharacters(in: .whitespaces).isEmpty {
                return LocalizedStringResource("Donne un nom à l'unité, ou vide son poids.", comment: "Aliment personnalisé : poids d'unité sans libellé.")
            }
            return nil
        case .portionGrams:
            let text = portionGramsText.trimmingCharacters(in: .whitespaces)
            if text.isEmpty {
                guard !portionLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return LocalizedStringResource("Indique le poids de l'unité.", comment: "Aliment personnalisé : unité sans poids.")
            }
            guard let grams = NutritionFormat.decimal(from: text) else { return Self.notANumber }
            guard CustomFoodRules.isValidPortionGrams(grams) else {
                return LocalizedStringResource("Plus de 0 g et 2 000 g au plus.", comment: "Aliment personnalisé : poids d'unité hors bornes.")
            }
            return nil
        }
    }

    private func rangeProblem(_ text: String, range: ClosedRange<Decimal>, message: LocalizedStringResource) -> LocalizedStringResource? {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        guard let value = NutritionFormat.decimal(from: text) else { return Self.notANumber }
        return range.contains(value) ? nil : message
    }

    private static let notANumber = LocalizedStringResource("Nombre attendu.", comment: "Aliment personnalisé : le champ n'est pas un nombre.")
    private static let kcalRangeMessage = LocalizedStringResource("De 0 à 900 kcal pour 100 g.", comment: "Aliment personnalisé : énergie hors bornes (RG18).")
    private static let gramsRangeMessage = LocalizedStringResource("De 0 à 100 g pour 100 g.", comment: "Aliment personnalisé : valeur hors bornes (RG18).")

    private static func tooLong(_ maximum: Int) -> LocalizedStringResource {
        LocalizedStringResource("\(maximum) caractères au plus.", comment: "Champ trop long : nombre maximal de caractères.")
    }

    // Les quatre valeurs obligatoires, chacune dans ses bornes.
    private var macros: (kcal: Decimal, protein: Decimal, carbs: Decimal, fat: Decimal)? {
        guard let kcal, CustomFoodRules.kcalRange.contains(kcal),
              let protein, CustomFoodRules.gramsRange.contains(protein),
              let carbs, CustomFoodRules.gramsRange.contains(carbs),
              let fat, CustomFoodRules.gramsRange.contains(fat) else { return nil }
        return (kcal, protein, carbs, fat)
    }

    // Protéines + glucides + lipides au-delà de 100 g pour 100 g.
    var macroSumTooHigh: Bool {
        guard let macros else { return false }
        return CustomFoodRules.macroSum(protein: macros.protein, carbs: macros.carbs, fat: macros.fat) > CustomFoodRules.maximumMacroSum
    }

    // Contrôle RG18, dès que les quatre valeurs sont saisies et dans leurs bornes (fibres et alcool comptés s'ils sont saisis).
    var energyCheck: EnergyCheck? {
        guard let macros, !macroSumTooHigh, let fiber, let alcohol else { return nil }
        if let fiber, !CustomFoodRules.gramsRange.contains(fiber) { return nil }
        if let alcohol, !CustomFoodRules.gramsRange.contains(alcohol) { return nil }
        let computed = CustomFoodRules.computedEnergy(
            protein: macros.protein, carbs: macros.carbs, fat: macros.fat, fiber: fiber, alcohol: alcohol
        )
        return EnergyCheck(
            declared: macros.kcal,
            computed: computed,
            tolerance: CustomFoodRules.tolerance(declared: macros.kcal),
            includesFiber: fiber != nil,
            includesAlcohol: alcohol != nil,
            isConsistent: CustomFoodRules.energyIsConsistent(declared: macros.kcal, computed: computed)
        )
    }

    // La saisie complète et valide, prête à l'envoi ; nil tant qu'un contrôle échoue.
    var draft: CustomFoodDraft? {
        guard CustomFoodRules.isValidName(name), problem(for: .name) == nil,
              let macros, let check = energyCheck, check.isConsistent,
              let fiber, let alcohol,
              problem(for: .portionLabel) == nil, problem(for: .portionGrams) == nil else { return nil }
        var portion: CustomFoodPortion?
        let label = portionLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !label.isEmpty {
            guard let grams = NutritionFormat.decimal(from: portionGramsText) else { return nil }
            portion = CustomFoodPortion(label: label, grams: grams)
        }
        var draft = CustomFoodDraft(
            nameFr: name.trimmingCharacters(in: .whitespacesAndNewlines),
            kcal: macros.kcal,
            protein: macros.protein,
            carbs: macros.carbs,
            fat: macros.fat,
            fiber: fiber,
            alcohol: alcohol,
            foodGroupID: foodGroupID
        )
        draft.containsMeat = containsMeat
        draft.containsPork = containsPork
        draft.containsAnimalProduct = containsAnimalProduct
        draft.containsAlcohol = containsAlcohol
        // Dans l'ordre de la liste affichée, pour un envoi stable.
        draft.allergenIDs = selectedAllergens.map(\.id)
        draft.portion = portion
        return draft
    }

    var canSave: Bool { !isSaving && draft != nil }

    // Envoie l'aliment. Renvoie l'aliment créé (pour l'ouvrir dans sa fiche), ou nil avec le message du refus.
    func save() async -> FoodDetail? {
        guard let draft, !isSaving else { return nil }
        isSaving = true
        defer { isSaving = false }
        submitError = nil
        let generation = session.generation
        do {
            let food = try await repository.createFood(draft)
            guard generation == session.generation else { return nil }
            return food
        } catch let error as AppError {
            guard generation == session.generation else { return nil }
            if session.handle(error, from: generation) { return nil }
            submitError = Self.submitMessage(for: error, languageCode: languageCode)
            return nil
        } catch {
            return nil
        }
    }
}

extension CustomFoodFormViewModel {
    // Message d'un refus. Pour un 400, la raison de l'API (en français) est la plus précise : elle s'affiche telle quelle
    // en français ; en anglais, le message du catalogue la remplace (relecture M5).
    static func submitMessage(for error: AppError, languageCode: String) -> LocalizedStringResource {
        if case .validation(let reason?) = error, !reason.isEmpty, languageCode.hasPrefix("fr") {
            return LocalizedStringResource("\(reason)", comment: "Raison du refus de l'API, affichée telle quelle.")
        }
        return error.message
    }
}

// Identité de l'objet : le formulaire poussé dans la pile de l'éditeur.
extension CustomFoodFormViewModel: Hashable {
    nonisolated static func == (lhs: CustomFoodFormViewModel, rhs: CustomFoodFormViewModel) -> Bool {
        lhs === rhs
    }

    nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}
