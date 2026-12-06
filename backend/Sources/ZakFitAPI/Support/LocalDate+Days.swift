import Foundation

extension LocalDate {
    /// Calendrier grégorien en UTC : un LocalDate n'a pas de fuseau, les calculs se font jour par jour
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// Minuit UTC de ce jour, seulement pour les calculs du calendrier
    private var utcMidnight: Date {
        Self.utcCalendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private init(utcMidnight date: Date) {
        self.init(date, in: TimeZone(identifier: "UTC")!)
    }

    /// Nombre de jours de `self` à `other` (négatif si `other` est avant), sans fuseau
    func days(to other: LocalDate) -> Int {
        Self.utcCalendar.dateComponents([.day], from: utcMidnight, to: other.utcMidnight).day!
    }

    /// Le jour décalé de `days` jours (négatif pour reculer)
    func adding(days: Int) -> LocalDate {
        LocalDate(utcMidnight: Self.utcCalendar.date(byAdding: .day, value: days, to: utcMidnight)!)
    }

    /// Lundi de la semaine ISO 8601 qui contient ce jour (RG38, 02-formules.md §8)
    var isoWeekStart: LocalDate {
        // weekday : 1 = dimanche … 7 = samedi ; décalage jusqu'au lundi précédent ou au jour même
        let weekday = Self.utcCalendar.component(.weekday, from: utcMidnight)
        return adding(days: -((weekday + 5) % 7))
    }

    /// Premier jour du mois civil de ce jour
    var monthStart: LocalDate {
        LocalDate(year: year, month: month, day: 1)!
    }
}
