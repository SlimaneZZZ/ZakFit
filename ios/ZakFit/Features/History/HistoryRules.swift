import Foundation

// Période montrée par l'écran Historique : une semaine ISO, un mois civil ou une plage choisie (RG38, US22).
enum HistoryWindow: Hashable, Sendable {
    case week(monday: LocalDate)
    case month(first: LocalDate)
    case range(from: LocalDate, to: LocalDate)

    // Une plage de plus de 62 jours est lue par semaine : le graphique reste lisible.
    static let maxDailyRangeDays = 62
    // Limite de l'API (bornes incluses).
    static let maxRangeDays = 366

    static func week(containing day: LocalDate) -> HistoryWindow {
        .week(monday: day.isoWeekMonday)
    }

    static func month(containing day: LocalDate) -> HistoryWindow {
        .month(first: day.firstOfMonth)
    }

    var from: LocalDate {
        switch self {
        case .week(let monday): monday
        case .month(let first): first
        case .range(let from, _): from
        }
    }

    // La fin peut être dans le futur : l'API l'accepte et laisse ces jours vides.
    var to: LocalDate {
        switch self {
        case .week(let monday): monday.adding(days: 6)
        case .month(let first): first.lastOfMonth
        case .range(_, let to): to
        }
    }

    var dayCount: Int { from.days(to: to) + 1 }

    var groupBy: HistoryGroupBy {
        switch self {
        case .week, .month: .day
        case .range: dayCount <= Self.maxDailyRangeDays ? .day : .week
        }
    }

    var isRange: Bool {
        if case .range = self { return true }
        return false
    }

    func contains(_ day: LocalDate) -> Bool { from <= day && day <= to }

    var previous: HistoryWindow {
        switch self {
        case .week(let monday): .week(monday: monday.adding(days: -7))
        case .month(let first): .month(first: first.adding(days: -1).firstOfMonth)
        case .range: self
        }
    }

    var next: HistoryWindow {
        switch self {
        case .week(let monday): .week(monday: monday.adding(days: 7))
        case .month(let first): .month(first: first.lastOfMonth.adding(days: 1))
        case .range: self
        }
    }
}

// Un jour de la période, lu dans une réponse `groupBy=day`.
struct HistoryDayEntry: Equatable, Identifiable, Sendable {
    enum Status: Equatable, Sendable {
        case finished
        case today
        case future
    }

    let date: LocalDate
    let consumedKcal: Decimal
    let burnedKcal: Decimal
    let burnedIncomplete: Bool
    let sessions: Int
    let activityMinutes: Int
    let mealsCount: Int
    // Cible de ce jour-là (RG52), nil sans objectif ou sans repas.
    let targetKcal: Int?
    let status: Status

    var id: LocalDate { date }
}

// Calculs de l'écran Historique. L'API calcule les sommes ; l'app ne fait que la moyenne et les jours dans l'objectif.
enum HistoryRules {
    // Règle 90-110 %, bornes incluses, sans arrondi (`AF:230`, `HistoryService.swift:11-17`).
    static func isInGoal(consumedKcal: Decimal, targetKcal: Int) -> Bool {
        guard targetKcal > 0 else { return false }
        let consumed = consumedKcal * 100
        let target = Decimal(targetKcal)
        return consumed >= target * 90 && consumed <= target * 110
    }

    // Les jours d'une réponse par jour, avec leur statut face à aujourd'hui.
    static func entries(of summary: HistorySummary, today: LocalDate) -> [HistoryDayEntry] {
        guard summary.groupBy == .day else { return [] }
        return summary.periods.compactMap { period in
            guard let date = period.start else { return nil }
            let status: HistoryDayEntry.Status = date < today ? .finished : (date == today ? .today : .future)
            return HistoryDayEntry(
                date: date,
                consumedKcal: period.consumed.kcal,
                burnedKcal: period.burnedKcal,
                burnedIncomplete: period.burnedIncomplete,
                sessions: period.sessions,
                activityMinutes: period.activityMinutes,
                mealsCount: period.mealsCount,
                targetKcal: period.targetKcal,
                status: status
            )
        }
    }

    // Jours terminés (avant aujourd'hui) qui ont au moins un repas (U3).
    static func finishedLoggedDays(_ entries: [HistoryDayEntry]) -> [HistoryDayEntry] {
        entries.filter { $0.status == .finished && $0.mealsCount > 0 }
    }

    // Moyenne du consommé des jours terminés ; nil s'il n'y en a aucun.
    static func average(_ entries: [HistoryDayEntry]) -> Decimal? {
        let days = finishedLoggedDays(entries)
        guard !days.isEmpty else { return nil }
        return days.reduce(Decimal.zero) { $0 + $1.consumedKcal } / Decimal(days.count)
    }

    // « X / Y jours dans l'objectif » : Y = jours terminés qui ont une cible, X = ceux dans 90-110 %.
    static func goalDays(_ entries: [HistoryDayEntry]) -> (inGoal: Int, withTarget: Int) {
        let days = finishedLoggedDays(entries).filter { $0.targetKcal != nil }
        let inGoal = days.filter { isInGoal(consumedKcal: $0.consumedKcal, targetKcal: $0.targetKcal!) }.count
        return (inGoal, days.count)
    }

    // Une ligne d'objectif par cible distincte (U2), de la plus basse à la plus haute.
    static func targets(_ entries: [HistoryDayEntry]) -> [Int] {
        Array(Set(entries.compactMap(\.targetKcal))).sorted()
    }

    // Liste « Jours » (U4) : jusqu'à aujourd'hui, du plus récent au plus ancien.
    static func listedDays(_ entries: [HistoryDayEntry]) -> [HistoryDayEntry] {
        entries.filter { $0.status != .future }.reversed()
    }
}

extension LocalDate {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    var firstOfMonth: LocalDate { LocalDate(year: year, month: month, day: 1)! }

    var lastOfMonth: LocalDate {
        let count = Self.utc.range(of: .day, in: .month, for: noon(in: Self.utc.timeZone))!.count
        return LocalDate(year: year, month: month, day: count)!
    }

    // Nombre de jours de `self` à `other` (négatif si `other` est avant).
    func days(to other: LocalDate) -> Int {
        Self.utc.dateComponents([.day], from: noon(in: Self.utc.timeZone), to: other.noon(in: Self.utc.timeZone)).day!
    }
}
