import Foundation
import Observation

// Filtres de la liste (RG32). Un changement relance le chargement depuis la première page.
struct ActivityFilters: Equatable {
    var categoryID: UUID?
    var period: ActivityPeriod = .last30Days
    var minDuration: ActivityMinDuration = .any
    var sort: ActivitySort = .dateDesc
}

// Un groupe de la liste : les séances d'un jour (tris par date), ou toute la liste sans en-tête (tris par type ou durée).
struct ActivitySection: Equatable, Identifiable {
    let day: LocalDate?
    let activities: [Activity]

    var id: String { day?.description ?? "all" }
}

// Note discrète après un enregistrement (contrat §3) : la séance est enregistrée, mais pas copiée dans Santé.
enum ActivitySaveNote: Equatable {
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

    private let service: ActivityService
    private let healthService: HealthKitService
    private let session: SessionStore
    private let language: FoodSearchLanguage
    private var loadedPage = 0
    // Éditeur montré en feuille, gardé jusqu'à sa fermeture.
    private var openedEditor: ActivityEditorViewModel?

    init(
        service: ActivityService,
        healthService: HealthKitService,
        session: SessionStore,
        language: FoodSearchLanguage = .app
    ) {
        self.service = service
        self.healthService = healthService
        self.session = session
        self.language = language
    }

    // Le jour du profil à cet instant (RG38).
    var today: LocalDate { LocalDate(Date(), in: session.profileTimeZone) }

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
        if case .loaded = state {} else { state = .loading }
        actionError = nil
        do {
            async let week = weekActivities()
            async let firstPage = service.activities(query(page: 1))
            if categories.isEmpty {
                categories = try await service.categories()
            }
            let page = try await firstPage
            let summary = try await week
            total = page.total
            loadedPage = 1
            weekSummary = summary
            state = .loaded(page.items)
        } catch let error as AppError {
            if !session.handle(error) {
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
        do {
            let page = try await service.activities(query(page: loadedPage + 1))
            // Une séance déjà affichée (liste changée entre deux pages) n'est pas répétée.
            let known = Set(current.map(\.id))
            state = .loaded(current + page.items.filter { !known.contains($0.id) })
            total = page.total
            loadedPage = page.page
        } catch let error as AppError {
            if !session.handle(error) {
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
            let result = try await service.activities(ActivityQuery(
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

    // Nouvelle séance.
    func makeEditor() -> ActivityEditorViewModel {
        saveNote = nil
        let editor = ActivityEditorViewModel(categories: categories, service: service, healthService: healthService, session: session)
        openedEditor = editor
        return editor
    }

    // « Modifier » (balayage, 40:1258) : le même éditeur, prérempli.
    func makeEditor(for activity: Activity) -> ActivityEditorViewModel {
        saveNote = nil
        let editor = ActivityEditorViewModel(
            activity: activity,
            categories: categories,
            service: service,
            healthService: healthService,
            session: session
        )
        openedEditor = editor
        return editor
    }

    // Feuille de l'éditeur fermée : la note de l'enregistrement s'affiche, puis la liste est relue.
    func editorClosed() async {
        saveNote = openedEditor?.saveNote
        openedEditor = nil
        await load()
    }

    // Suppression après la confirmation de l'écran, puis rechargement (la carte de la semaine change aussi).
    @discardableResult
    func delete(_ activity: Activity) async -> Bool {
        guard deletingActivityID == nil else { return false }
        deletingActivityID = activity.id
        defer { deletingActivityID = nil }
        actionError = nil
        saveNote = nil
        do {
            try await service.deleteActivity(id: activity.id)
            // Retrait immédiat, avant la relecture : la ligne ne réapparaît pas pendant le chargement.
            if case .loaded(let current) = state {
                state = .loaded(current.filter { $0.id != activity.id })
                total = max(0, total - 1)
            }
            await load()
            return true
        } catch let error as AppError {
            if !session.handle(error) {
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
