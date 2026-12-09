import Foundation
import Observation

// Éditeur d'une séance (UC08, UC09, UC11 ; Figma 27:713) : type, début, durée, calories facultatives
// et estimation par MET quand les calories sont laissées vides. Création (POST) ou modification (PATCH).
// Après une création, la séance est copiée dans Santé si l'accord santé est actif (contrat §3, RG33).
@MainActor
@Observable
final class ActivityEditorViewModel: Identifiable {
    static let durationRange = 1...600
    static let kcalRange: ClosedRange<Decimal> = 0...5000

    enum Mode: Equatable, Sendable {
        case create
        case edit(Activity)
    }

    enum EstimateState: Equatable, Sendable {
        // Pas d'estimation à montrer : type ou durée manquants, ou calories saisies.
        case none
        case loading
        case loaded(ActivityEstimate)
        case failed(AppError)
    }

    let mode: Mode
    private(set) var categories: [ActivityCategory]
    private(set) var type: ActivityType?
    var performedAt: Date
    var durationText: String
    var kcalText: String
    private(set) var estimate: EstimateState = .none
    private(set) var isSaving = false
    private(set) var error: AppError?
    private(set) var categoriesError: AppError?

    @ObservationIgnored private let repository: any ActivityRepository
    @ObservationIgnored private let healthService: any HealthService
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let onSaved: @MainActor (Activity, ActivitySaveNote?) async -> Void
    @ObservationIgnored private let initial: (typeID: UUID?, performedAt: Date, duration: String, kcal: String)
    @ObservationIgnored private var estimateNumber = 0

    // Nouvelle séance : maintenant, sans type ni durée.
    init(
        categories: [ActivityCategory],
        repository: any ActivityRepository,
        healthService: any HealthService,
        clock: any Clock,
        session: SessionStore,
        onSaved: @escaping @MainActor (Activity, ActivitySaveNote?) async -> Void = { _, _ in }
    ) {
        mode = .create
        self.categories = categories
        let now = clock.now()
        performedAt = now
        durationText = ""
        kcalText = ""
        self.repository = repository
        self.healthService = healthService
        self.clock = clock
        self.session = session
        self.onSaved = onSaved
        initial = (nil, now, "", "")
    }

    // Séance enregistrée : type, début et durée repris ; les calories seulement si elles ont été saisies.
    init(
        activity: Activity,
        categories: [ActivityCategory],
        repository: any ActivityRepository,
        healthService: any HealthService,
        clock: any Clock,
        session: SessionStore,
        onSaved: @escaping @MainActor (Activity, ActivitySaveNote?) async -> Void = { _, _ in }
    ) {
        mode = .edit(activity)
        self.categories = categories
        type = categories.type(id: activity.typeID)
        performedAt = activity.performedAt
        durationText = String(activity.durationMin)
        let kcal = activity.kcalStatus == .entered ? activity.kcal.map(Self.kcalField) ?? "" : ""
        kcalText = kcal
        self.repository = repository
        self.healthService = healthService
        self.clock = clock
        self.session = session
        self.onSaved = onSaved
        initial = (activity.typeID, activity.performedAt, String(activity.durationMin), kcal)
    }

    var isEditing: Bool { mode != .create }

    var editedActivity: Activity? {
        if case .edit(let activity) = mode { return activity }
        return nil
    }

    // Type affiché : celui choisi, ou le nom gardé par la séance si son type n'est plus au référentiel (archivé).
    var typeName: LocalizedName? { type?.name ?? editedActivity?.typeName }

    var category: ActivityCategory? { categories.category(id: type?.categoryID ?? editedActivity?.categoryID) }

    var now: Date { clock.now() }

    // MARK: - Contrôles (RG30, RG31)

    var durationMin: Int? {
        let text = durationText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(text) else { return nil }
        return value
    }

    // Durée tapée mais hors de 1 à 600, ou illisible.
    var isDurationInvalid: Bool {
        guard !durationText.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        guard let durationMin else { return true }
        return !Self.durationRange.contains(durationMin)
    }

    var validDuration: Int? {
        guard let durationMin, Self.durationRange.contains(durationMin) else { return nil }
        return durationMin
    }

    // Calories tapées (virgule ou point). nil si le champ est vide.
    var kcal: Decimal? { NutritionFormat.decimal(from: kcalText) }

    var isKcalEmpty: Bool { kcalText.trimmingCharacters(in: .whitespaces).isEmpty }

    var isKcalInvalid: Bool {
        guard !isKcalEmpty else { return false }
        guard let kcal else { return true }
        return !Self.kcalRange.contains(kcal)
    }

    var isInFuture: Bool { performedAt > clock.now() }

    // En modification, une séance dont le type n'est plus au référentiel (archivé) garde son type :
    // l'API l'accepte tant qu'il n'est pas changé (relecture du lot A, m1).
    var canSave: Bool {
        !isSaving && (type != nil || isEditing) && validDuration != nil && !isKcalInvalid && !isInFuture
    }

    // Type retenu : celui choisi, ou celui de la séance modifiée.
    private var typeID: UUID? { type?.id ?? editedActivity?.typeID }

    var hasChanges: Bool {
        typeID != initial.typeID || performedAt != initial.performedAt
            || durationText != initial.duration || kcalText != initial.kcal
    }

    func selectType(_ type: ActivityType) {
        self.type = type
        error = nil
    }

    // MARK: - Référentiel et estimation

    // Le référentiel n'a pas encore été lu (liste en échec) : l'éditeur le lit lui-même.
    func loadCategoriesIfNeeded() async {
        guard categories.isEmpty else { return }
        let generation = session.generation
        do {
            let loaded = try await repository.categories()
            guard generation == session.generation else { return }
            categories = loaded
            categoriesError = nil
            if type == nil, let activity = editedActivity {
                type = loaded.type(id: activity.typeID)
            }
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                categoriesError = error
            }
        } catch {}
    }

    // Clé de l'estimation : elle change avec le type, la durée et la présence de calories saisies.
    struct EstimateKey: Equatable, Sendable {
        let typeID: UUID?
        let durationMin: Int?
        let kcalEntered: Bool
    }

    var estimateKey: EstimateKey {
        EstimateKey(typeID: type?.id, durationMin: validDuration, kcalEntered: !isKcalEmpty)
    }

    // Estimation de l'API (MET net × dernier poids) pour le type et la durée, quand les calories sont vides (RG31).
    func refreshEstimate() async {
        estimateNumber += 1
        let number = estimateNumber
        guard let type, let duration = validDuration, isKcalEmpty else {
            estimate = .none
            return
        }
        if case .loaded = estimate {} else { estimate = .loading }
        let generation = session.generation
        do {
            let result = try await repository.estimate(typeID: type.id, durationMin: duration)
            guard number == estimateNumber, generation == session.generation else { return }
            estimate = .loaded(result)
        } catch let error as AppError {
            guard number == estimateNumber, generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                estimate = .failed(error)
            }
        } catch {
            // Tâche annulée : la saisie a changé, une autre estimation suit.
        }
    }

    // MARK: - Enregistrement

    // POST ou PATCH. Renvoie true si la séance est enregistrée (la feuille se ferme).
    func save() async -> Bool {
        guard canSave, let duration = validDuration else { return false }
        isSaving = true
        defer { isSaving = false }
        error = nil
        let generation = session.generation
        do {
            let saved: Activity
            var note: ActivitySaveNote?
            switch mode {
            case .create:
                guard let type else { return false }
                let draft = ActivityDraft(typeID: type.id, performedAt: performedAt, durationMin: duration, kcal: isKcalEmpty ? nil : kcal)
                saved = try await repository.createActivity(draft)
                guard generation == session.generation else { return false }
                note = await copyToHealth(saved, compendiumCode: type.compendiumCode, generation: generation)
            case .edit(let activity):
                let changes = changes(from: activity, type: type, duration: duration)
                saved = changes.isEmpty ? activity : try await repository.updateActivity(id: activity.id, changes)
            }
            guard generation == session.generation else { return false }
            await onSaved(saved, note)
            return true
        } catch let error as AppError {
            guard generation == session.generation else { return false }
            if !session.handle(error, from: generation) {
                self.error = error
            }
            return false
        } catch {
            return false
        }
    }

    // Les seuls champs changés. Calories vidées après une saisie : nouvelle estimation (`kcal: null`).
    // Sans type (archivé, absent du référentiel), activityTypeID n'est pas envoyé.
    func changes(from activity: Activity, type: ActivityType?, duration: Int) -> ActivityChanges {
        var changes = ActivityChanges()
        if let type, type.id != activity.typeID { changes.typeID = type.id }
        if performedAt != activity.performedAt { changes.performedAt = performedAt }
        if duration != activity.durationMin { changes.durationMin = duration }
        if isKcalEmpty {
            // Une séance « sans calories » (unknown) n'est réestimée par l'API que sur un kcal null explicite :
            // sans lui, l'estimation montrée dans l'éditeur ne serait jamais appliquée (relecture du lot A, I1).
            if activity.kcalStatus == .entered || (activity.kcalStatus == .unknown && !changes.isEmpty) {
                changes.kcal = .reestimate
            }
        } else if let kcal, kcal != activity.kcal || activity.kcalStatus != .entered {
            changes.kcal = .entered(kcal)
        }
        return changes
    }

    // Écrit la séance dans Santé si l'accord santé est actif, puis envoie son UUID à l'API (RG33).
    // Un échec ne fait jamais échouer l'enregistrement : au plus une note discrète.
    private func copyToHealth(_ activity: Activity, compendiumCode: String, generation: SessionGeneration) async -> ActivitySaveNote? {
        guard hasActiveHealthConsent else { return nil }
        do {
            let kcal = activity.kcal.map { NSDecimalNumber(decimal: $0).doubleValue }
            guard let healthUUID = try await healthService.saveWorkout(
                compendiumCode: compendiumCode, start: activity.performedAt, durationMin: activity.durationMin, kcal: kcal
            ) else { return nil }
            guard generation == session.generation else { return nil }
            _ = try await repository.linkHealthWorkout(activityID: activity.id, healthUUID: healthUUID)
            return nil
        } catch is CancellationError {
            return nil
        } catch let error as AppError {
            // Un 401 ou un 403 « compte » met fin à la session, même ici.
            session.handle(error, from: generation)
            return .healthCopyFailed
        } catch {
            return .healthCopyFailed
        }
    }

    private var hasActiveHealthConsent: Bool {
        if case .signedIn(let profile) = session.state { return profile.healthConsentActive }
        return false
    }

    // Texte du champ des calories : sans séparateur de milliers, 2 décimales au plus.
    static func kcalField(_ value: Decimal) -> String {
        NutritionFormat.gramsField(value)
    }
}
