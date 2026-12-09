import Foundation

// Affichage des valeurs nutritionnelles au format de la langue : kcal entières, grammes à 1 décimale au plus.
// Le champ des grammes a son propre format (`gramsField`), relu sans perte.
// L'arrondi suit celui de l'API (.plain, la moitié en s'éloignant de zéro) : 225,5 kcal s'affiche 226.
enum NutritionFormat {
    static func kcal(_ value: Decimal) -> String {
        value.rounded(scale: 0).formatted(.number.precision(.fractionLength(0)))
    }

    static func grams(_ value: Decimal) -> String {
        value.rounded(scale: 1).formatted(.number.precision(.fractionLength(0...1)))
    }

    // Décimales d'une quantité en grammes : l'API arrondit à 2 décimales avant le calcul (RG24).
    static let gramsFractionDigits = 2

    // Texte du champ des grammes : sans séparateur de milliers, pour être relu tel quel par `decimal(from:)`
    // (« 1500 » et non « 1 500 » ou « 1,500 »), et sans perte jusqu'à 2 décimales (« 12,25 »).
    static func gramsField(_ value: Decimal, locale: Locale = .autoupdatingCurrent) -> String {
        value.rounded(scale: gramsFractionDigits).formatted(
            .number.grouping(.never).precision(.fractionLength(0...gramsFractionDigits)).locale(locale)
        )
    }

    // Saisie bornée à 2 décimales : les chiffres tapés au-delà, après la virgule ou le point, sont ignorés.
    static func limitingGramsDecimals(_ text: String) -> String {
        guard let separator = text.firstIndex(where: { $0 == "," || $0 == "." }) else { return text }
        var result = String(text[...separator])
        var digits = 0
        for character in text[text.index(after: separator)...] {
            if character.isNumber {
                digits += 1
                if digits > gramsFractionDigits { continue }
            }
            result.append(character)
        }
        return result
    }

    // Quantité tapée par l'utilisateur : virgule ou point, espaces autour ignorés. nil si ce n'est pas un nombre.
    static func decimal(from text: String) -> Decimal? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty,
              cleaned.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              cleaned.filter({ $0 == "." }).count <= 1,
              cleaned.contains(where: \.isNumber) else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }
}

extension LocalDate {
    // Midi de ce jour dans un fuseau : un instant sûr pour afficher le jour ou le passer à un DatePicker.
    func noon(in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
}

extension UserProfile {
    // Fuseau du profil (RG38). Un identifiant inconnu de l'appareil reprend celui de l'iPhone.
    var zone: TimeZone { TimeZone(identifier: timeZone) ?? .current }
}

extension SessionStore {
    // Fuseau du profil connecté, ou celui de l'iPhone hors session.
    var profileTimeZone: TimeZone {
        switch state {
        case .signedIn(let profile), .needsConsent(let profile):
            profile.zone
        case .launching, .launchFailed, .signedOut, .guestTour:
            .current
        }
    }
}
