import Foundation
import Vapor

extension Request {
    /// Plage `from` et `to` (jours locaux, bornes incluses), facultatifs l'un et l'autre.
    /// Sans `to`, la plage finit aujourd'hui ; sans `from`, elle commence `defaultDays` jours avant la fin, fin comprise.
    /// Fin avant le début : 400 ; plus de `maxDays` jours : 400.
    func dayRange(today: LocalDate, defaultDays: Int, maxDays: Int = 366) throws -> (from: LocalDate, to: LocalDate) {
        let from = try queryLocalDate("from")
        let to = try queryLocalDate("to") ?? max(today, from ?? today)
        let start = from ?? to.adding(days: -(defaultDays - 1))
        guard start <= to else { throw DateRangeError.order }
        guard start.days(to: to) < maxDays else { throw DateRangeError.tooLong }
        return (start, to)
    }
}
