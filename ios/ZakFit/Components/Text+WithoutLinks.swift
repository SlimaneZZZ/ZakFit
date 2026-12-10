import SwiftUI

extension Text {
    // Un texte localisé est lu comme du Markdown : « nom@domaine.fr » deviendrait un lien
    // bleu et cliquable. Les indications et les erreurs restent du texte simple.
    init(withoutLinks resource: LocalizedStringResource) {
        var string = AttributedString(localized: resource)
        string.link = nil
        self.init(string)
    }
}
