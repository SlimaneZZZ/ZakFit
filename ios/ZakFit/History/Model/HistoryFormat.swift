import Foundation

// Libellés de dates de l'historique, au format de la langue et dans le fuseau du profil (RG38).
enum HistoryFormat {
    private static func style(_ timeZone: TimeZone) -> Date.FormatStyle {
        var style = Date.FormatStyle.dateTime
        style.timeZone = timeZone
        return style
    }

    // « Mardi 25 novembre », avec l'année si ce n'est pas celle d'aujourd'hui.
    static func dayTitle(_ date: LocalDate, today: LocalDate, timeZone: TimeZone) -> String {
        var format = style(timeZone).weekday(.wide).day().month(.wide)
        if date.year != today.year { format = format.year() }
        return date.noon(in: timeZone).formatted(format).capitalizedFirstLetter
    }

    // Initiale du jour sous une barre : « L », « M »… (« M », « T »… en anglais).
    static func weekdayInitial(_ date: LocalDate, timeZone: TimeZone) -> String {
        date.noon(in: timeZone).formatted(style(timeZone).weekday(.narrow))
    }

    // Numéro du jour sous une barre du mois.
    static func dayNumber(_ date: LocalDate, timeZone: TimeZone) -> String {
        date.noon(in: timeZone).formatted(style(timeZone).day())
    }

    // « Décembre 2026 ».
    static func monthTitle(_ date: LocalDate, timeZone: TimeZone) -> String {
        date.noon(in: timeZone).formatted(style(timeZone).month(.wide).year()).capitalizedFirstLetter
    }

    // « 7–13 décembre », « 30 novembre – 6 décembre » (« December 7 – 13 » en anglais) : intervalle au format
    // de la langue (relecture m4) ; l'année seulement si elle n'est pas celle d'aujourd'hui.
    static func weekTitle(from: LocalDate, to: LocalDate, today: LocalDate, timeZone: TimeZone, locale: Locale = .current) -> String {
        let showsYear = from.year != today.year || to.year != today.year
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var format = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).day().month(.wide)
        if showsYear { format = format.year() }
        return (from.noon(in: timeZone)..<to.noon(in: timeZone)).formatted(format)
    }

    // « Du 1er au 7 novembre », « Du 28 octobre au 3 novembre » (U5).
    static func rangeTitle(from: LocalDate, to: LocalDate, today: LocalDate, timeZone: TimeZone) -> String {
        let french = Locale.current.language.languageCode?.identifier == "fr"
        let showsYear = from.year != today.year || to.year != today.year
        var end = style(timeZone).day().month(.wide)
        if showsYear { end = end.year() }
        let endText = dayText(to, format: end, french: french, timeZone: timeZone)
        if from == to {
            return String(localized: "Le \(endText)", comment: "Période d'un seul jour, par exemple « Le 7 novembre ».")
        }
        let sameMonth = from.month == to.month && from.year == to.year
        var start = style(timeZone).day()
        // En anglais, le mois accompagne toujours le premier jour (« From November 1 to November 7 »).
        if !sameMonth || !french { start = start.month(.wide) }
        if from.year != to.year { start = start.year() }
        let startText = dayText(from, format: start, french: french, timeZone: timeZone)
        return String(localized: "Du \(startText) au \(endText)", comment: "Plage de dates, par exemple « Du 1er au 7 novembre ».")
    }

    // Le 1er du mois s'écrit « 1er » en français.
    private static func dayText(_ date: LocalDate, format: Date.FormatStyle, french: Bool, timeZone: TimeZone) -> String {
        let text = date.noon(in: timeZone).formatted(format)
        guard french, date.day == 1, text.hasPrefix("1") else { return text }
        return "1er" + text.dropFirst()
    }

    // Titre de la période affichée.
    static func windowTitle(_ window: HistoryWindow, today: LocalDate, timeZone: TimeZone) -> String {
        switch window {
        case .week(let monday):
            weekTitle(from: monday, to: monday.adding(days: 6), today: today, timeZone: timeZone)
        case .month(let first):
            monthTitle(first, timeZone: timeZone)
        case .range(let from, let to):
            rangeTitle(from: from, to: to, today: today, timeZone: timeZone)
        }
    }
}

fileprivate extension String {
    // « mardi 25 novembre » → « Mardi 25 novembre » : seule la première lettre change.
    var capitalizedFirstLetter: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
