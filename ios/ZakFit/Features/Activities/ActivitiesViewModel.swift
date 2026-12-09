import Foundation
import Observation

// Filtres de la liste (RG32). Un changement relance le chargement depuis la première page.
struct ActivityFilters: Equatable, Sendable {
    var categoryID: UUID?
    var period: ActivityPeriod = .last30Days
    var minDuration: ActivityMinDuration = .any
    var sort: ActivitySort = .dateDesc
}

// Un groupe de la liste : les séances d'un jour (tris par date), ou toute la liste sans en-tête (tris par type ou durée).
struct ActivitySection: Equatable, Identifiable, Sendable {
    let day: LocalDate?
    let activities: [Activity]

    var id: String { day?.description ?? "all" }
}

// Note discrète après un enregistrement (contrat §3) : la séance est enregistrée, mais pas copiée dans Santé.
enum ActivitySaveNote: Equatable, Sendable {
    case healthCopyFailed
}

// Écran Activités (UC10, Figma 27:522) : carte « Cette semaine », filtres, liste groupée par jour, pages de 20.
// Rien n'est gardé sur l'appareil : chaque ouverture relit l'API.
@MainActor
@Observable
final class ActivitiesViewModel {
    static let pageSize = 20

    var filters = ActivityFilters()
    private(set) var state: LoadState<[Activity]> = .idle
    private(set) var categories: [ActivityCategory] = []
    private(set) var weekSummary: ActivityWeekSummary?
    private(set) var total = 0
    private(set) var isLoadingMore = false
    // Échec d'une action (suppression, page suivante) : la liste reste en place, le bandeau l'explique.
    private(set) var actionError: AppError?
    private(set) var saveNote: ActivitySaveNote?
    private(set) var deletingActivityID: UUID?

    @ObservationIgnored private let repository: any ActivityRepository
    @ObservationIgnored private let healthService: any HealthService
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let language: FoodSearchLanguage
    @ObservationIgnored private var loadNumber = 0
    @ObservationIgnored private var loadedPage = 0

    init(
        repository: any ActivityRepository,
        healthService: any HealthService,
        clock: any Clock,
        session: SessionStore,
        language: FoodSearchLanguage = .app
    ) {
        self.repository = repository
        self.healthService = healthService
        self.clock = clock
        self.session = session
        self.language = language
    }

    // Le jour du profil à cet instant (RG38).
    var today: LocalDate { LocalDate(clock.now(), in: session.profileTimeZone) }

    var activities: [Activity] {
        guard case .loaded(let activities) = state else { return [] }
        return activities
    }

    var hasMore: Bool { activities.count < total }

    // Groupes par jour dans l'ordre de la liste, ou un seul groupe pour les tris par type ou par durée.
    var sections: [ActivitySection] {
        let activities = activities
        guard !activities.isEmpty else { return [] }
        guard filters.sort.groupsByDay else { return [ActivitySection(day: nil, activities: activities)] }
        var sections: [ActivitySection] = []
        for activity in activities {
            if let last = sections.last, last.day == activity.performedOn {
                sections[sections.count - 1] = ActivitySection(day: last.day, activities: last.activities + [activity])
            } else {
                sections.append(ActivitySection(day: activity.performedOn, activities: [activity]))
            }
        }
        return sections
    }

    func query(page: Int) -> ActivityQuery {
        ActivityQuery(
            categoryID: filters.categoryID,
            from: filters.period.firstDay(today: today),
            to: nil,
            minDuration: filters.minDuration == .any ? nil : filters.minDuration.rawValue,
            sort: filters.sort,
            language: language,
            page: page,
            per: Self.pageSize
        )
    }

    func category(id: UUID) -> ActivityCategory? {
        categories.category(id: id)
    }

    // Première page des filtres courants, carte de la semaine et référentiel (une fois).
    // Un rechargement garde la liste affichée jusqu'à la réponse.
    func load() async {
        loadNumber += 1
        let number = loadNumber
        if case .loaded = state {} else { state = .loading }
        actionError = nil
        let generation = session.generation
        do {
            async let week = weekActivities()
            async let firstPage = repository.activities(query(page: 1))
            if categories.isEmpty {
                let loaded = try await repository.categories()
                guard number == loadNumber, generation == session.generation else { return }
                categories = loaded
            }
            let page = try await firstPage
            let summary = try await week
            guard number == loadNumber, generation == session.generation else { return }
            total = page.total
            loadedPage = 1
            weekSummary = summary
            state = .loaded(page.items)
        } catch let error as AppError {
            guard number == loadNumber, generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                state = .failed(error)
            }
        } catch {
            // Tâche annulée (filtre changé) : le chargement suivant prend le relais.
        }
    }

    // Page suivante, ajoutée au bas de la liste.
    func loadMore() async {
        guard hasMore, !isLoadingMore, case .loaded(let current) = state else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let number = loadNumber
        let generation = session.generation
        do {
            let page = try await repository.activities(query(page: loadedPage + 1))
            guard number == loadNumber, generation == session.generation else { return }
            // Une séance déjà affichée (liste changée entre deux pages) n'est pas répétée.
            let known = Set(current.map(\.id))
            state = .loaded(current + page.items.filter { !known.contains($0.id) })
            total = page.total
            loadedPage = page.page
        } catch let error as AppError {
            guard number == loadNumber, generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                actionError = error
            }
        } catch {}
    }

    // Séances de la semaine ISO en cours (lundi → aujourd'hui), toutes pages lues : la carte « Cette semaine ».
    private func weekActivities() async throws -> ActivityWeekSummary {
        let today = today
        var all: [Activity] = []
        var page = 1
        while page <= 10 {
            let result = try await repository.activities(ActivityQuery(
                from: today.isoWeekMonday, to: today, sort: .dateDesc, page: page, per: 100
            ))
            all += result.items
            guard result.hasMore else { break }
            page += 1
        }
        return ActivityWeekSummary(activities: all)
    }

    func selectCategory(_ id: UUID?) {
        filters.categoryID = id
    }

    // Nouvelle séance. Après l'enregistrement, la liste est rechargée.
    func makeEditor() -> ActivityEditorViewModel {
        saveNote = nil
        return ActivityEditorViewModel(
            categories: categories,
            repository: repository,
            healthService: healthService,
            clock: clock,
            session: session,
            onSaved: { [weak self] _, note in
                self?.activitySaved(note: note)
            }
        )
    }

    // « Modifier » (balayage, 40:1258) : le même éditeur, prérempli.
    func makeEditor(for activity: Activity) -> ActivityEditorViewModel {
        saveNote = nil
        return ActivityEditorViewModel(
            activity: activity,
            categories: categories,
            repository: repository,
            healthService: healthService,
            clock: clock,
            session: session,
            onSaved: { [weak self] _, note in
                self?.activitySaved(note: note)
            }
        )
    }

    // Rechargement lancé après un enregistrement : la feuille se ferme sans l'attendre (relecture du lot A, m4).
    @ObservationIgnored private(set) var reloadTask: Task<Void, Never>?

    func activitySaved(note: ActivitySaveNote?) {
        saveNote = note
        reloadTask = Task { [weak self] in await self?.load() }
    }

    // Suppression après la confirmation de l'écran, puis rechargement (la carte de la semaine change aussi).
    @discardableResult
    func delete(_ activity: Activity) async -> Bool {
        guard deletingActivityID == nil else { return false }
        deletingActivityID = activity.id
        defer { deletingActivityID = nil }
        actionError = nil
        saveNote = nil
        let generation = session.generation
        do {
            try await repository.deleteActivity(id: activity.id)
            guard generation == session.generation else { return false }
            // Retrait immédiat, avant la relecture : la ligne ne réapparaît pas pendant le chargement.
            if case .loaded(let current) = state {
                state = .loaded(current.filter { $0.id != activity.id })
                total = max(0, total - 1)
            }
            await load()
            return true
        } catch let error as AppError {
            guard generation == session.generation else { return false }
            if !session.handle(error, from: generation) {
                actionError = error
            }
            return false
        } catch {
            return false
        }
    }

    func clearMessages() {
        actionError = nil
        saveNote = nil
    }
}
