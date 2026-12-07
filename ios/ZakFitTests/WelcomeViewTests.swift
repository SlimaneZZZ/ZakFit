import Foundation
import Testing
@testable import ZakFit

// Place des boutons de l'accueil : barre fixe ou défilement, selon le texte et la hauteur disponible.
struct WelcomeViewTests {
    @Test func accessibilitySizeAlwaysScrollsTheButtons() {
        #expect(WelcomeView.actionsScrollWithContent(isAccessibilitySize: true, availableHeight: 1_000, actionsHeight: 100))
    }

    // iPhone 17 Pro en taille normale : environ 105 points de boutons sur 778 : barre fixe.
    @Test func normalTextOnATallScreenKeepsTheBar() {
        #expect(!WelcomeView.actionsScrollWithContent(isAccessibilitySize: false, availableHeight: 778, actionsHeight: 105))
    }

    // Petit écran (écran extérieur d'un iPhone pliable, fenêtre réduite) : la barre dépasserait un quart.
    @Test func shortScreenScrollsTheButtons() {
        #expect(WelcomeView.actionsScrollWithContent(isAccessibilitySize: false, availableHeight: 380, actionsHeight: 105))
    }

    // Avant la première mesure, on garde la mise en page habituelle.
    @Test func unknownHeightKeepsTheBar() {
        #expect(!WelcomeView.actionsScrollWithContent(isAccessibilitySize: false, availableHeight: 0, actionsHeight: 0))
    }
}
