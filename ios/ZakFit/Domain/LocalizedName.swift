import Foundation

// Nom en français et, parfois, en anglais (aliment, unité, allergène). L'app suit sa langue d'affichage (RG49) ;
// un nom anglais absent, comme celui d'un aliment personnalisé, reprend le français.
struct LocalizedName: Equatable, Hashable, Sendable {
    let fr: String
    let en: String?

    func text(languageCode: String?) -> String {
        if languageCode == "en", let en, !en.isEmpty { return en }
        return fr
    }

    // Langue choisie par l'app parmi celles du catalogue (fr ou en).
    var localized: String {
        text(languageCode: Bundle.main.preferredLocalizations.first)
    }
}
