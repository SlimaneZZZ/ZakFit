import Foundation
import Observation

// Écran Historique (UC24, US22) : une semaine ISO, un mois civil ou une plage choisie, lus en un appel. Une plage de
// plus de 62 jours est lue par semaine pour le graphique, et par jour en même temps pour la moyenne et l'objectif.
// « Aujourd'hui » se calcule dans le fuseau du profil (RG38) ; la période suivante n'est jamais proposée au-delà.
@MainActor
@Observable
final class HistoryViewModel {
    enum Scope: Hashable, CaseIterable {
        case week
        case month
    }

    // Semaine ou mois : le segmenté. Une plage choisie dans la feuille remplace la période jusqu'au retour.
    private(set) var scope: Scope = .week
    private(set) var window: HistoryWindow
    private(set) var state: LoadState<HistorySummary> = .idle
    // Échec d'un rechargement de la période déjà affichée : le contenu reste, le bandeau l'explique.
    private(set) var refreshError: AppError?
    // Plage longue (plus de 62 jours, lue par semaine) : la même plage lue par jour, pour la moyenne et les jours dans
    // l'objectif (relecture H m3, décision du 09/12). nil pour une fenêtre lue par jour.
    private(set) var dailyStatsSummary: HistorySummary?

    @ObservationIgnored private let repository: any HistoryRepository
    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private let session: SessionStore
    // Numéro du dernier chargement lancé : la réponse d'un chargement dépassé est ignorée.
    @ObservationIgnored private var loadNumber = 0
    // Dernier « aujourd'hui » vu au chargement : la période qui le contenait suit le jour suivant (relecture logique, I2).
    @ObservationIgnored private var knownToday: LocalDate

    init(repository: any HistoryRepository, clock: any Clock, session: SessionStore) {
        self.repository = repository
        self.clock = clock
        self.session = session
        let today = LocalDate(clock.now(), in: session.profileTimeZone)
        window = .week(containing: today)
        knownToday = today
    }

    // Le jour du profil à cet instant (RG38).
    var today: LocalDate { LocalDate(clock.now(), in: session.profileTimeZone) }

    var timeZone: TimeZone { session.profileTimeZone }

    // La période suivante commencerait après aujourd'hui : chevron désactivé.
    var canShowNext: Bool { !window.isRange && window.to < today }

    func setScope(_ scope: Scope) {
        self.scope = scope
        let anchor = window.isRange || window.contains(today) ? today : min(window.from, today)
        window = Self.window(for: scope, containing: anchor)
    }

    // Retour à la période du segmenté après une plage, sur celle qui contient aujourd'hui.
    func leaveRange() {
        window = Self.window(for: scope, containing: today)
    }

    func showPrevious() {
        guard !window.isRange else { return }
        window = window.previous
    }

    func showNext() {
        guard canShowNext else { return }
        window = window.next
    }

    // Plage de la feuille Date range : bornée à aujourd'hui et à 366 jours (U5).
    func showRange(from: LocalDate, to: LocalDate) {
        let end = min(max(from, to), today)
        let start = min(min(from, to), end)
        let limited = max(start, end.adding(days: -(HistoryWindow.maxRangeDays - 1)))
        window = .range(from: limited, to: end)
    }

    private static func window(for scope: Scope, containing day: LocalDate) -> HistoryWindow {
        switch scope {
        case .week: .week(containing: day)
        case .month: .month(containing: day)
        }
    }

    // MARK: Contenu

    var summary: HistorySummary? {
        if case .loaded(let summary) = state, summary.from == window.from, summary.to == window.to { return summary }
        return nil
    }

    // Jours de la réponse (vide pour une plage lue par semaine).
    var entries: [HistoryDayEntry] {
        guard let summary else { return [] }
        return HistoryRules.entries(of: summary, today: today)
    }

    // Lecture par jour d'une plage longue, si elle correspond bien à la fenêtre affichée.
    private var dailyStats: HistorySummary? {
        guard let summary, summary.groupBy != .day, let daily = dailyStatsSummary, daily.groupBy == .day,
              daily.from == window.from, daily.to == window.to else { return nil }
        return daily
    }

    // La plage longue affichée a sa moyenne et ses jours dans l'objectif (H m3).
    var hasLongRangeStats: Bool { dailyStats != nil }

    // Jours qui servent à la moyenne et aux jours dans l'objectif : ceux de la réponse par jour, ou ceux du second
    // appel pour une plage longue. Le graphique et la liste gardent `entries` (par semaine, sans ligne d'objectif).
    var statsEntries: [HistoryDayEntry] {
        if let dailyStats { return HistoryRules.entries(of: dailyStats, today: today) }
        return entries
    }

    var average: Decimal? { HistoryRules.average(statsEntries) }

    var goalDays: (inGoal: Int, withTarget: Int) { HistoryRules.goalDays(statsEntries) }

    var listedDays: [HistoryDayEntry] { HistoryRules.listedDays(entries) }

    // Semaines d'une plage longue, jusqu'à aujourd'hui, de la plus récente à la plus ancienne.
    var listedWeeks: [HistoryPeriod] {
        guard let summary, summary.groupBy == .week else { return [] }
        return summary.periods.filter { ($0.start ?? today) <= today }.reversed()
    }

    // MARK: Chargement

    // Charge la période affichée. Un rechargement de la même période garde l'écran en place (U8).
    func load() async {
        let today = self.today
        // Semaine ou mois en cours quitté pendant que l'app vivait : la période passe à celle d'aujourd'hui.
        if !window.isRange, window.contains(knownToday), today > knownToday, !window.contains(today) {
            window = Self.window(for: scope, containing: today)
        }
        knownToday = today
        // Fuseau changé ou minuit passé à l'envers : pas de période qui commence après aujourd'hui.
        if window.from > today { window = Self.window(for: scope, containing: today) }
        let requested = window
        loadNumber += 1
        let number = loadNumber
        let keepsContent: Bool
        if case .loaded(let current) = state, current.from == requested.from, current.to == requested.to,
           current.groupBy == requested.groupBy {
            // Même période : le contenu reste affiché pendant le rechargement.
            keepsContent = true
        } else {
            keepsContent = false
            state = .loading
        }
        refreshError = nil
        // Lue avant la requête : la réponse d'une session close ne touche pas la suivante.
        let generation = session.generation
        do {
            let result: HistorySummary
            let daily: HistorySummary?
            if requested.groupBy == .day {
                result = try await repository.summary(from: requested.from, to: requested.to, groupBy: .day)
                daily = nil
            } else {
                // Plage longue : les deux appels partent ensemble ; les deux réussissent, ou l'ensemble échoue.
                let repository = self.repository
                async let grouped = repository.summary(from: requested.from, to: requested.to, groupBy: requested.groupBy)
                async let byDay = repository.summary(from: requested.from, to: requested.to, groupBy: .day)
                (result, daily) = try await (grouped, byDay)
            }
            guard number == loadNumber, generation == session.generation else { return }
            dailyStatsSummary = daily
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
            // Tâche annulée (changement de période) : le chargement suivant prend le relais.
        }
    }
}
