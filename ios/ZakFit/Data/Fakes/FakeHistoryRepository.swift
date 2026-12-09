import Foundation

#if DEBUG
// Faux historique, en mémoire. Il lit les repas et les séances des faux dépôts de la session (un repas ou une séance
// saisis dans les autres onglets apparaissent ici), et ajoute deux semaines de repas passés réalistes (cible 2 440).
// Il applique les règles de l'API : périodes même vides, semaines ISO et mois civils coupés à la plage,
// cible comptée seulement pour un jour qui a un repas (RG52), séances sans calories hors somme (RG31), jour futur refusé.
final class FakeHistoryRepository: HistoryRepository {
    private let meals: any DayRepository
    private let activities: any ActivityRepository
    private let clock: any Clock
    private let timeZone: TimeZone
    private let seededMeals: [LocalDate: [Meal]]
    private let target: DayCalorieTarget

    init(
        meals: any DayRepository,
        activities: any ActivityRepository,
        clock: any Clock = SystemClock(),
        timeZone: TimeZone = TimeZone(identifier: "Europe/Paris")!,
        seedsPastDays: Bool = true
    ) {
        self.meals = meals
        self.activities = activities
        self.clock = clock
        self.timeZone = timeZone
        let today = LocalDate(clock.now(), in: timeZone)
        target = FakeFoodCatalog.calorieTarget(today: today)
        seededMeals = seedsPastDays ? Self.pastMeals(today: today, instant: clock.now()) : [:]
    }

    func summary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) async throws -> HistorySummary {
        guard from <= to else { throw AppError.validation(reason: "La fin de la plage précède son début.") }
        guard from.days(to: to) < HistoryWindow.maxRangeDays else {
            throw AppError.validation(reason: "La plage compte 366 jours au plus.")
        }
        let days = try await dayRecords(from: from, to: to)
        let groups = Self.groups(from: from, to: to, groupBy: groupBy)
        let periods = groups.map { group in
            Self.period(days.filter { group.contains($0.date) }, start: group.lowerBound, end: group.upperBound)
        }
        return HistorySummary(
            from: from,
            to: to,
            groupBy: groupBy,
            periods: periods,
            totals: Self.period(days, start: nil, end: nil)
        )
    }

    func day(_ date: LocalDate) async throws -> HistoryDay {
        let today = LocalDate(clock.now(), in: timeZone)
        guard date <= today else { throw AppError.validation(reason: "Le jour demandé ne peut pas être dans le futur.") }
        let record = try await dayRecords(from: date, to: date)[0]
        return HistoryDay(
            date: date,
            meals: record.meals,
            consumed: record.meals.map(\.totals).total,
            activities: record.activities.sorted { $0.performedAt < $1.performedAt },
            burned: record.burned,
            activeEnergyKcal: nil,
            calorieTarget: targetKcal(on: date) == nil ? nil : target,
            weighIn: nil
        )
    }

    // MARK: Jours

    private struct DayRecord {
        let date: LocalDate
        let meals: [Meal]
        let activities: [Activity]
        let target: Int?

        var burned: BurnedSummary {
            BurnedSummary(
                kcal: activities.compactMap(\.kcal).reduce(0, +),
                sessions: activities.count,
                minutes: activities.reduce(0) { $0 + $1.durationMin },
                incomplete: activities.contains { $0.kcalStatus == .unknown }
            )
        }
    }

    private func targetKcal(on date: LocalDate) -> Int? {
        date >= target.effectiveFrom ? target.kcal : nil
    }

    private func dayRecords(from: LocalDate, to: LocalDate) async throws -> [DayRecord] {
        let today = LocalDate(clock.now(), in: timeZone)
        let lastDay = min(to, today)
        var sessions: [Activity] = []
        if from <= lastDay {
            sessions = try await activities.activities(ActivityQuery(from: from, to: lastDay, page: 1, per: 1000)).items
        }
        var records: [DayRecord] = []
        var date = from
        while date <= to {
            if date > today {
                records.append(DayRecord(date: date, meals: [], activities: [], target: nil))
            } else {
                let saved = try await meals.day(date).meals
                let dayMeals = (seededMeals[date] ?? []) + saved
                let daySessions = sessions.filter { $0.performedOn == date }
                records.append(DayRecord(
                    date: date,
                    meals: dayMeals,
                    activities: daySessions,
                    target: dayMeals.isEmpty ? nil : targetKcal(on: date)
                ))
            }
            date = date.adding(days: 1)
        }
        return records
    }

    // MARK: Périodes

    private static func groups(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) -> [ClosedRange<LocalDate>] {
        var groups: [ClosedRange<LocalDate>] = []
        var start = from
        while start <= to {
            let natural: LocalDate = switch groupBy {
            case .day: start
            case .week: start.isoWeekMonday.adding(days: 6)
            case .month: start.lastOfMonth
            }
            let end = min(natural, to)
            groups.append(start...end)
            start = end.adding(days: 1)
        }
        return groups
    }

    private static func period(_ days: [DayRecord], start: LocalDate?, end: LocalDate?) -> HistoryPeriod {
        let burned = days.map(\.burned)
        let targets = days.compactMap(\.target)
        return HistoryPeriod(
            start: start,
            end: end,
            consumed: days.flatMap(\.meals).map(\.totals).total,
            burnedKcal: burned.reduce(0) { $0 + $1.kcal },
            burnedIncomplete: burned.contains(where: \.incomplete),
            sessions: burned.reduce(0) { $0 + $1.sessions },
            activityMinutes: burned.reduce(0) { $0 + $1.minutes },
            mealsCount: days.reduce(0) { $0 + $1.meals.count },
            daysLogged: days.filter { !$0.meals.isEmpty }.count,
            targetKcal: targets.isEmpty ? nil : targets.reduce(0, +),
            daysWithTarget: targets.count
        )
    }

    // MARK: Repas des jours passés

    // 14 jours avant aujourd'hui, 4 repas par jour, autour de la cible : certains jours dans 90-110 %, d'autres non.
    private static func pastMeals(today: LocalDate, instant: Date) -> [LocalDate: [Meal]] {
        let factors: [Decimal] = [0.97, 1.03, 0.94, 1.15, 0.99, 0.86, 1.02, 1.05, 0.92, 1.12, 0.98, 1.01, 0.88, 1.04]
        var result: [LocalDate: [Meal]] = [:]
        for (index, factor) in factors.enumerated() {
            let date = today.adding(days: -(index + 1))
            let createdAt = instant.addingTimeInterval(-Double(index + 1) * 86_400)
            result[date] = plan.map { type, entries in
                let lines = entries.map { food, grams in
                    line(food: food, grams: (grams * factor * Decimal(string: "0.86")!).rounded(scale: 0))
                }
                return Meal(
                    id: UUID(),
                    mealType: type,
                    eatenOn: date,
                    origin: .manual,
                    lines: lines,
                    totals: lines.map(\.values).total,
                    createdAt: createdAt,
                    updatedAt: createdAt
                )
            }
        }
        return result
    }

    private static let plan: [(MealType, [(FoodDetail, Decimal)])] = [
        (.breakfast, [(FakeFoodCatalog.oatFlakes, 80), (FakeFoodCatalog.semiSkimmedMilk, 250), (FakeFoodCatalog.banana, 120)]),
        (.lunch, [(FakeFoodCatalog.chickenBreast, 180), (FakeFoodCatalog.cookedWhiteRice, 300), (FakeFoodCatalog.oliveOil, 15)]),
        (.snack, [(FakeFoodCatalog.wholemealSandwichBread, 60), (FakeFoodCatalog.peanutButter, 30)]),
        (.dinner, [
            (FakeFoodCatalog.rawEgg, 150), (FakeFoodCatalog.curedHam, 80), (FakeFoodCatalog.cookedWhiteRice, 250),
            (FakeFoodCatalog.oliveOil, 15), (FakeFoodCatalog.wholemealSandwichBread, 80),
        ]),
    ]

    private static func line(food: FoodDetail, grams: Decimal) -> MealLine {
        MealLine(
            id: UUID(),
            foodID: food.id,
            ciqualCode: food.ciqualCode,
            foodName: food.name,
            foodIsArchived: false,
            quantityG: grams,
            portion: nil,
            values: food.per100g.line(grams: grams),
            estimatedG: nil
        )
    }
}
#endif
