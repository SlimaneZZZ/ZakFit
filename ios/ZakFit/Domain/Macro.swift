import SwiftUI

// Les trois macronutriments, avec les codes de l'API (`macros[].macro`, `alerts[].macro`).
// Base commune du tableau de bord et de l'historique (09/12).
enum Macro: String, Codable, CaseIterable, Hashable, Sendable {
    case protein
    case carbs
    case fat

    var title: LocalizedStringResource {
        switch self {
        case .protein: "Protéines"
        case .carbs: "Glucides"
        case .fat: "Lipides"
        }
    }

    var color: Color {
        switch self {
        case .protein: .macroProtein
        case .carbs: .macroCarbs
        case .fat: .macroFat
        }
    }
}
