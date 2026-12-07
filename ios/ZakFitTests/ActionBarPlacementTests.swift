import Foundation
import Testing
@testable import ZakFit

// Règle commune de la barre de boutons (accueil et consentement), mesurée sur l'iPhone Duo le 07/12.
struct ActionBarPlacementTests {
    // Duo fermé, texte normal : environ 120 points de boutons sur 678 : barre fixe.
    @Test func closedDuoWithNormalTextKeepsTheBar() {
        #expect(!ActionBarPlacement.scrollsWithContent(isAccessibilitySize: false, availableHeight: 678, actionsHeight: 120))
    }

    // Duo fermé, texte XXL : les deux boutons prenaient plus de la moitié de l'écran du consentement.
    @Test func closedDuoWithAccessibilityTextScrollsTheButtons() {
        #expect(ActionBarPlacement.scrollsWithContent(isAccessibilitySize: true, availableHeight: 678, actionsHeight: 370))
    }

    // Duo ouvert (669 points de haut, plus large que haut) : même règle, seule la hauteur compte.
    @Test func openDuoWithNormalTextKeepsTheBar() {
        #expect(!ActionBarPlacement.scrollsWithContent(isAccessibilitySize: false, availableHeight: 669, actionsHeight: 120))
    }

    // Le seuil est le quart de la hauteur : juste au-dessus, les boutons défilent.
    @Test func barAboveAQuarterOfTheHeightScrolls() {
        #expect(ActionBarPlacement.scrollsWithContent(isAccessibilitySize: false, availableHeight: 400, actionsHeight: 101))
        #expect(!ActionBarPlacement.scrollsWithContent(isAccessibilitySize: false, availableHeight: 400, actionsHeight: 100))
    }
}
