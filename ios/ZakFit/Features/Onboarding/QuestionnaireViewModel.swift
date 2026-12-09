import Foundation
import Observation

// Étapes du questionnaire (Figma 20:208 → 21:199 → 21:276 → 22:286 / 22:367 → 22:431).
// Le numéro suit la barre de 6 étapes, dont la 1re est le consentement.
enum QuestionnaireStep: Int, Sendable, Comparable {
    case profile = 2
    case activity = 3
    case diet = 4
    case goal = 5
    case permissions = 6

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

// Usage du questionnaire : le démarrage, ou un de ses écrans repris depuis les réglages (décision Q5).
enum QuestionnaireMode: Equatable, Sendable {
    // Après le consentement accordé, ou depuis Objectifs : tout le parcours.
    case onboarding
    // Réglages « Profil » : année, sexe, taille, puis niveau et orientation.
    case editProfile
    // Réglages « Régimes et allergènes ».
    case editDiet
    // « Modifier l'objectif » : calculé (avec consentement) ou saisi.
    case editGoal

    var steps: [QuestionnaireStep] {
        switch self {
        case .onboarding: [.profile, .activity, .diet, .goal, .permissions]
        case .editProfile: [.profile, .activity]
        case .editDiet: [.diet]
        case .editGoal: [.goal]
        }
    }
}

@MainActor
@Observable
final class QuestionnaireViewModel {
    let mode: QuestionnaireMode
    let consentActive: Bool
    private(set) var step: QuestionnaireStep

    // 20:208
    var birthYearText = ""
    var sex: Sex?
    var heightText = ""
    var weightText = ""
    // 21:199
    var activityLevel: ActivityLevel?
    var orientation: GoalOrientation?
    // 21:276
    var meatPreference: MeatPreference? = .standard
    var isVegetarian = false {
        didSet {
            if isVegetarian { meatPreference = nil } else { isVegan = false; if meatPreference == nil { meatPreference = .standard } }
        }
    }
    var isVegan = false {
        didSet { if isVegan && !isVegetarian { isVegetarian = true } }
    }
    var selectedAllergenIDs: Set<UUID> = []
    private(set) var allergens: [Allergen] = []
    // 22:286 et 22:367
    private(set) var computedGoal: LoadState<CalorieGoal> = .idle
    private(set) var showsManualGoal: Bool
    var manualKcalText = ""
    // 22:431
    private(set) var healthAccessRequested = false
    private(set) var notificationsGranted: Bool?

    private(set) var isLoadingProfile = false
    private(set) var isSubmitting = false
    private(set) var error: AppError?
    // Écart de saisie, affiché sous le champ.
    private(set) var fieldErrors: [Field: LocalizedStringResource] = [:]
    // Une note discrète si Santé a refusé d'écrire la première pesée.
    private(set) var healthWriteFailed = false
    private(set) var savedGoal: CalorieGoal?
    private(set) var isFinished = false

    enum Field: Hashable, Sendable {
        case birthYear, height, weight, manualKcal
    }

    @ObservationIgnored private let healthProfileRepository: any HealthProfileRepository
    @ObservationIgnored private let calorieGoalRepository: any CalorieGoalRepository
    @ObservationIgnored private let foodRepository: any FoodRepository
    @ObservationIgnored private let weighInRecorder: WeighInRecorder
    @ObservationIgnored private let reminderRepository: any ReminderSettingsRepository
    @ObservationIgnored private let notificationScheduler: any NotificationScheduler
    @ObservationIgnored private let healthService: any HealthService
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let onFinish: @MainActor (CalorieGoal?) -> Void
    // « Modifier l'objectif » : l'objectif en place à l'ouverture, rendu par « Annuler » (relecture logique, I1).
    @ObservationIgnored private let originalGoal: CalorieGoal?
    @ObservationIgnored private var hasLoaded = false

    init(
        mode: QuestionnaireMode,
        environment: AppEnvironment,
        consentActive: Bool,
        currentGoal: CalorieGoal? = nil,
        onFinish: @escaping @MainActor (CalorieGoal?) -> Void
    ) {
        self.mode = mode
        self.consentActive = consentActive
        step = mode.steps[0]
        // Un objectif saisi se modifie sur sa valeur : l'ouverture n'écrit rien (relecture logique, I1).
        originalGoal = mode == .editGoal ? currentGoal : nil
        let keepsManualGoal = originalGoal?.mode == .manual
        if let originalGoal, keepsManualGoal {
            manualKcalText = String(originalGoal.manualKcal ?? originalGoal.effectiveKcal)
        }
        // Sans consentement, l'objectif se saisit à la main (RG10, 22:367).
        showsManualGoal = !consentActive || keepsManualGoal
        healthProfileRepository = environment.healthProfileRepository
        calorieGoalRepository = environment.calorieGoalRepository
        foodRepository = environment.foodRepository
        weighInRecorder = WeighInRecorder(repository: environment.weighInRepository, healthService: environment.healthService)
        reminderRepository = environment.reminderSettingsRepository
        notificationScheduler = environment.notificationScheduler
        healthService = environment.healthService
        clock = environment.clock
        session = environment.session
        self.onFinish = onFinish
    }

    var steps: [QuestionnaireStep] { mode.steps }
    var isFirstStep: Bool { step == steps.first }
    var isLastStep: Bool { step == steps.last }
    // « Plus tard » : partout dans le démarrage, sauf sur Permissions (Figma).
    var showsLater: Bool { mode == .onboarding && step != .permissions }
    // Le poids ne se saisit qu'au démarrage : il devient la première pesée (RG39).
    var asksWeight: Bool { mode == .onboarding }
    var healthAvailable: Bool { healthService.isAvailable }

    var currentYear: Int { LocalDate(clock.now(), in: session.profileTimeZone).year }

    // Lit le profil de santé (préremplissage) et les allergènes.
    func load() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        if steps.contains(.diet) {
            allergens = (try? await foodRepository.allergens()) ?? []
        }
        if consentActive && mode != .editGoal {
            isLoadingProfile = true
            defer { isLoadingProfile = false }
            let generation = session.generation
            do {
                let profile = try await healthProfileRepository.fetchHealthProfile()
                guard generation == session.generation else { return }
                prefill(with: profile)
            } catch let error as AppError {
                guard generation == session.generation else { return }
                if !session.handle(error, from: generation) { self.error = error }
            } catch {}
        }
        if step == .goal { await enterGoalStep() }
    }

    private func prefill(with profile: HealthProfile) {
        if let year = profile.birthYear { birthYearText = String(year) }
        sex = profile.sex
        if let height = profile.heightCm { heightText = String(height) }
        if let weight = profile.currentWeightKg, mode == .onboarding { weightText = WeightInput.text(weight) }
        activityLevel = profile.activityLevel
        orientation = profile.goalOrientation
        isVegetarian = profile.isVegetarian
        isVegan = profile.isVegan
        meatPreference = profile.isVegetarian ? nil : (profile.meatPreference ?? .standard)
        selectedAllergenIDs = Set(profile.allergens.map(\.id))
    }

    func toggleAllergen(_ id: UUID) {
        if selectedAllergenIDs.contains(id) { selectedAllergenIDs.remove(id) } else { selectedAllergenIDs.insert(id) }
    }

    var canContinue: Bool {
        guard !isSubmitting else { return false }
        switch step {
        case .profile:
            return !birthYearText.isEmpty && sex != nil && !heightText.isEmpty && (!asksWeight || !weightText.isEmpty)
        case .activity:
            return activityLevel != nil && orientation != nil
        case .diet, .permissions:
            return true
        case .goal:
            if showsManualGoal { return !manualKcalText.isEmpty }
            if case .loaded = computedGoal { return true }
            return false
        }
    }

    // Retour à l'étape précédente, sans rien annuler côté serveur.
    // De la saisie à l'objectif calculé : le calcul est demandé s'il ne l'a pas encore été.
    func goBack() async {
        error = nil
        fieldErrors = [:]
        if step == .goal, showsManualGoal, consentActive {
            showsManualGoal = false
            if case .idle = computedGoal { await enterGoalStep() }
            return
        }
        guard let index = steps.firstIndex(of: step), index > 0 else { return }
        step = steps[index - 1]
    }

    // « Fixer mon objectif moi-même » (22:286 → 22:367).
    func chooseManualGoal() {
        error = nil
        if let goal = computedGoal.loadedValue, manualKcalText.isEmpty { manualKcalText = String(goal.effectiveKcal) }
        showsManualGoal = true
    }

    // « Continuer », « Valider cet objectif », « Enregistrer » ou « C'est parti ».
    func submit() async {
        guard canContinue else { return }
        error = nil
        fieldErrors = [:]
        isSubmitting = true
        defer { isSubmitting = false }
        let generation = session.generation
        do {
            switch step {
            case .profile: try await saveProfileStep()
            case .activity: try await saveActivityStep()
            case .diet: try await saveDietStep()
            case .goal: try await saveGoalStep()
            case .permissions: break
            }
            guard generation == session.generation, fieldErrors.isEmpty else { return }
            await advance()
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) { self.error = error }
        } catch {}
    }

    // « Plus tard » : le reste du questionnaire attend, il reste accessible depuis Objectifs.
    func later() {
        finish()
    }

    // « Annuler » (réglages) : rien n'est gardé. Un objectif saisi remplacé par le calcul pendant
    // la modification est réécrit tel qu'il était (relecture logique, I1).
    func cancel() async {
        guard let originalGoal, originalGoal.mode == .manual, savedGoal?.mode == .computed else {
            finish()
            return
        }
        error = nil
        isSubmitting = true
        defer { isSubmitting = false }
        let generation = session.generation
        do {
            let restored = try await calorieGoalRepository.saveManualGoal(kcal: originalGoal.manualKcal ?? originalGoal.effectiveKcal)
            guard generation == session.generation else { return }
            savedGoal = restored
            finish()
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) { self.error = error }
        } catch {}
    }

    private func advance() async {
        guard let index = steps.firstIndex(of: step), index + 1 < steps.count else {
            finish()
            return
        }
        step = steps[index + 1]
        if step == .goal { await enterGoalStep() }
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        onFinish(savedGoal)
    }

    // MARK: Étapes

    // Contrôles RG12, RG13 avant l'envoi : l'API les refait.
    private func saveProfileStep() async throws {
        let years = HealthBounds.birthYears(currentYear: currentYear)
        let year = Int(birthYearText.trimmingCharacters(in: .whitespaces))
        if year.map({ !years.contains($0) }) ?? true {
            fieldErrors[.birthYear] = LocalizedStringResource("Entre \(String(years.lowerBound)) et \(String(years.upperBound)) : ZakFit est réservé aux 18 ans et plus.", comment: "Erreur : année de naissance hors bornes (RG12). Bornes : 1900 et l'année d'il y a 18 ans.")
        }
        let height = Int(heightText.trimmingCharacters(in: .whitespaces))
        if height.map({ !HealthBounds.heightCm.contains($0) }) ?? true {
            fieldErrors[.height] = LocalizedStringResource("Entre 100 et 250 cm.", comment: "Erreur : taille hors bornes (RG13).")
        }
        var weight: Decimal?
        if asksWeight {
            weight = WeightInput.kilograms(from: weightText)
            if weight == nil {
                fieldErrors[.weight] = LocalizedStringResource("Entre 30 et 300 kg.", comment: "Erreur : poids hors bornes (RG13).")
            }
        }
        guard fieldErrors.isEmpty, let year, let height, let sex else { return }
        _ = try await healthProfileRepository.updateHealthProfile(
            HealthProfileChanges(birthYear: year, sex: sex, heightCm: height)
        )
        if let weight {
            let timeZone = session.profileTimeZone
            // Saisie explicite du jour : elle remplace une pesée déjà notée aujourd'hui (RG39).
            let outcome = try await weighInRecorder.record(
                kg: weight,
                day: LocalDate(clock.now(), in: timeZone),
                timeZone: timeZone,
                consentActive: consentActive,
                replaceExisting: true
            )
            healthWriteFailed = outcome.healthWriteFailed
        }
    }

    private func saveActivityStep() async throws {
        guard let activityLevel, let orientation else { return }
        _ = try await healthProfileRepository.updateHealthProfile(
            HealthProfileChanges(activityLevel: activityLevel, goalOrientation: orientation)
        )
    }

    private func saveDietStep() async throws {
        let diet = HealthProfileChanges.Diet(
            meatPreference: isVegetarian ? nil : (meatPreference ?? .standard),
            isVegetarian: isVegetarian,
            isVegan: isVegan,
            allergenIDs: allergens.map(\.id).filter(selectedAllergenIDs.contains)
        )
        _ = try await healthProfileRepository.updateHealthProfile(HealthProfileChanges(diet: diet))
    }

    private func saveGoalStep() async throws {
        if showsManualGoal {
            guard let kcal = Self.wholeNumber(from: manualKcalText) else {
                fieldErrors[.manualKcal] = LocalizedStringResource("Nombre entier attendu.", comment: "Erreur : objectif saisi avec une virgule, un point ou d'autres caractères que des chiffres.")
                return
            }
            guard CalorieBounds.manualKcal.contains(kcal) else {
                fieldErrors[.manualKcal] = LocalizedStringResource("Entre 1 200 et 6 000 kcal.", comment: "Erreur : objectif saisi hors bornes (RG35).")
                return
            }
            savedGoal = try await calorieGoalRepository.saveManualGoal(kcal: kcal)
        } else if let goal = computedGoal.loadedValue {
            savedGoal = goal
        }
    }

    // Objectif saisi : des chiffres seulement. « 1500,5 » ou « 250,0 » sont refusés, au lieu d'être lus 15005
    // et 2500 en retirant le séparateur (relecture du lot B). Le séparateur de milliers est permis s'il sépare
    // des groupes de 3 chiffres : une espace (« 1 800 ») ou celui de la langue (« 1,800 » en anglais,
    // « 1.800 » en allemand), jamais une décimale (« 1800.5 », relecture R2, m1).
    static func wholeNumber(from text: String, locale: Locale = .current) -> Int? {
        let grouping = locale.groupingSeparator ?? ""
        let groups = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(omittingEmptySubsequences: false) { $0.isWhitespace || String($0) == grouping }
        guard let first = groups.first,
              groups.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              groups.count == 1 || (first.count <= 3 && groups.dropFirst().allSatisfy { $0.count == 3 })
        else { return nil }
        return Int(groups.joined())
    }

    // 22:286 : l'API calcule et enregistre l'objectif (PUT en mode calculé), l'écran en montre le détail.
    // Sans consentement, ou si le calcul n'est pas possible (409), on passe à la saisie (22:367).
    private func enterGoalStep() async {
        guard consentActive else {
            showsManualGoal = true
            return
        }
        guard !showsManualGoal else { return }
        computedGoal = .loading
        let generation = session.generation
        do {
            let goal = try await calorieGoalRepository.saveComputedGoal()
            guard generation == session.generation else { return }
            computedGoal = .loaded(goal)
            savedGoal = goal
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if session.handle(error, from: generation) { return }
            computedGoal = .failed(error)
            if case .conflict = error {
                showsManualGoal = true
            }
        } catch {}
    }

    func retryComputedGoal() async {
        await enterGoalStep()
    }

    // MARK: Permissions (22:431)

    // « Autoriser l'accès à Santé » : la feuille d'autorisation de Santé, type par type.
    func requestHealthAccess() async {
        do {
            try await healthService.requestAuthorization()
        } catch {
            // Refus ou Santé indisponible : l'app fonctionne sans.
        }
        healthAccessRequested = true
    }

    // « Autoriser les notifications » : puis les rappels activés sont programmés (RG42).
    // Les rappels lus pour un compte qui n'est plus connecté ne sont pas programmés (relecture du lot B, Q1).
    func requestNotifications() async {
        let generation = session.generation
        let granted = await notificationScheduler.requestAuthorization()
        guard generation == session.generation else { return }
        notificationsGranted = granted
        guard granted else { return }
        if let settings = try? await reminderRepository.fetchReminderSettings(), generation == session.generation {
            await notificationScheduler.schedule(settings)
        }
    }
}

extension LoadState {
    var loadedValue: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }
}
