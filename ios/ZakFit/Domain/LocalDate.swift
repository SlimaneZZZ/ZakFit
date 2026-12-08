import Foundation

// Jour du calendrier, sans heure ni fuseau, comme dans l'API (06-architecture §2). Encodé en "AAAA-MM-JJ",
// jamais converti en Date : le passage d'un instant à un jour se fait avec le fuseau du profil.
struct LocalDate: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    // Calendrier sans fuseau à décalage : sert à contrôler un jour et à compter les jours.
    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    init?(year: Int, month: Int, day: Int) {
        let components = DateComponents(year: year, month: month, day: day)
        // Refuse un jour impossible, comme le 31 février.
        guard let date = Self.utcCalendar.date(from: components),
              Self.utcCalendar.dateComponents([.year, .month, .day], from: date) == components else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        self.init(year: year, month: month, day: day)
    }

    // Le jour local d'un instant dans un fuseau (RG38) : en général celui du profil.
    init(_ instant: Date, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: instant)
        self.year = components.year!
        self.month = components.month!
        self.day = components.day!
    }

    var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    // Jour décalé de `days` jours (négatif pour reculer), mois et années compris.
    func adding(days: Int) -> LocalDate {
        let components = DateComponents(year: year, month: month, day: day, hour: 12)
        let date = Self.utcCalendar.date(from: components)!
        let shifted = Self.utcCalendar.date(byAdding: .day, value: days, to: date)!
        return LocalDate(shifted, in: Self.utcCalendar.timeZone)
    }

    static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = LocalDate(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Jour attendu au format AAAA-MM-JJ : \(text)")
        }
        self = value
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
