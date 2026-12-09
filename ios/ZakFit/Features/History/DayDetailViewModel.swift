import Foundation
import Observation

// Day detail (UC24, Figma 29:981) : un jour passé ou aujourd'hui, lu en un appel.
// Le référentiel des activités donne la difficulté et l'illustration des séances, comme l'onglet Activités.
@MainActor
@Observable
final class DayDetailViewModel {
    let date: LocalDate
    private(set) var state: LoadState<HistoryDay> = .idle
    // Échec d'un rechargement : le jour reste affiché, le bandeau l'explique.
    private(set) var refreshError: AppError?
    private(set) var categories: [ActivityCategory] = []

    @ObservationIgnored private let repository: any HistoryRepository
    @ObservationIgnored private let activityRepository: any ActivityRepository
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private var loadNumber = 0

    init(
        date: LocalDate,
        repository: any HistoryRepository,
        activityRepository: any ActivityRepository,
        clock: any Clock,
        session: SessionStore
    ) {
        self.date = date
        self.repository = repository
        self.activityRepository = activityRepository
        self.clock = clock
        self.session = session
    }

    var today: LocalDate { LocalDate(clock.now(), in: session.profileTimeZone) }

    var timeZone: TimeZone { session.profileTimeZone }

    // Un jour terminé se juge sur la règle 90-110 % (U12) ; aujourd'hui reste neutre.
    var isFinished: Bool { date < today }

    var day: HistoryDay? {
        if case .loaded(let day) = state { return day }
        return nil
    }

    // Pourcentage de la cible du jour (RG52), nil sans cible.
    var percentOfTarget: Decimal? {
        guard let day, let target = day.calorieTarget, target.kcal > 0 else { return nil }
        return day.consumed.kcal * 100 / Decimal(target.kcal)
    }

    // Pourcentage affiché, à l'unité. Un jour terminé hors objectif ne doit pas afficher « 90 % » ni « 110 % »,
    // bornes de la règle : l'arrondi va alors vers l'extérieur (89,9996 → 89, 110,0004 → 111).
    var displayedPercent: Int? {
        guard let percent = percentOfTarget else { return nil }
        let rounded = NSDecimalNumber(decimal: percent.rounded(scale: 0)).intValue
        guard status == .outOfGoal, (90...110).contains(rounded) else { return rounded }
        let value = NSDecimalNumber(decimal: percent).doubleValue
        return value < 100 ? Int(value.rounded(.down)) : Int(value.rounded(.up))
    }

    var status: DayGoalStatus? {
        guard let day, let target = day.calorieTarget else { return nil }
        guard isFinished else { return .inProgress }
        return HistoryRules.isInGoal(consumedKcal: day.consumed.kcal, targetKcal: target.kcal) ? .inGoal : .outOfGoal
    }

    // Une séance au moins a des calories estimées : « (estimé) » après les kcal brûlées (RG31).
    var burnedIsEstimated: Bool {
        day?.activities.contains { $0.kcalStatus == .estimated } ?? false
    }

    func type(of activity: Activity) -> ActivityType? {
        categories.type(id: activity.typeID)
    }

    func load() async {
        // Jamais de jour futur (400) : l'écran n'en reçoit pas, mais un fuseau changé pourrait en créer un.
        guard date <= today else {
            state = .failed(.validation(reason: nil))
            return
        }
        loadNumber += 1
        let number = loadNumber
        let keepsContent = day != nil
        if !keepsContent { state = .loading }
        refreshError = nil
        let generation = session.generation
        do {
            async let detail = repository.day(date)
            if categories.isEmpty {
                // Le référentiel ne sert qu'à l'illustration et à la difficulté : son échec n'empêche pas l'écran.
                let loaded = (try? await activityRepository.categories()) ?? []
                if number == loadNumber, generation == session.generation { categories = loaded }
            }
            let result = try await detail
            guard number == loadNumber, generation == session.generation else { return }
            state = .loaded(result)
        } catch let error as AppError {
            guard number == loadNumber, generation == session.generation else { return }
            if !session.handle(error, from: generation) {
                if keepsContent {
                    refreshError = error
                } else {
                    state = .failed(error)
                }
            }
        } catch {
            // Tâche annulée : l'écran a été quitté.
        }
    }
}

// Statut de Day detail (U12) : vert pour un jour terminé dans 90-110 %, orange hors objectif, neutre aujourd'hui.
enum DayGoalStatus: Equatable, Sendable {
    case inGoal
    case outOfGoal
    case inProgress
}
