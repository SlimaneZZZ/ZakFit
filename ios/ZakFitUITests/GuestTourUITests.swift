import XCTest

// Visite sans compte (cas « Découvrir l'app ») : sans API, toujours actif. Les Services lisent les données
// d'exemple ; une écriture ouvre l'alerte « Créer un compte ».
final class GuestTourUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    // Accueil → « Découvrir l'app sans compte » → bandeau → « + » → alerte → « Créer un compte » → inscription.
    @MainActor
    func testDiscoverThenAlertLeadsToSignUp() throws {
        launch(with: "-ZakFitUITestsResetSession")

        // 1. Accueil : l'inscription reste l'action principale, le lien de la visite est en dessous.
        let discover = element("welcome.discover")
        XCTAssertTrue(discover.waitForExistence(timeout: 15), "Le lien « Découvrir l'app sans compte » manque.")
        XCTAssertTrue(element("welcome.createAccount").exists)
        XCTAssertTrue(element("welcome.logIn").exists)
        discover.tap()

        // 2. Onglet Aujourd'hui de la visite : bandeau « Exemple » et chiffres d'exemple.
        let banner = element("guestTour.banner")
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "Le bandeau de la visite n'apparaît pas.")
        XCTAssertTrue(banner.label.contains("Exemple"), "Bandeau : \(banner.label)")
        XCTAssertTrue(element("dashboard.ring").waitForExistence(timeout: 10), "Le tableau de bord d'exemple ne s'affiche pas.")

        // 3. « + » : l'alerte s'ouvre à la place de l'éditeur de repas.
        element("dashboard.addMeal").tap()
        let createAccount = app.alerts.buttons["guestTour.createAccount"].firstMatch
        XCTAssertTrue(createAccount.waitForExistence(timeout: 10), "L'alerte « Créer un compte » ne s'ouvre pas.")
        XCTAssertFalse(element("editor.save").exists, "L'éditeur de repas ne doit pas s'ouvrir pendant la visite.")

        // 4. « Créer un compte » : fin de la visite, écran d'inscription.
        createAccount.tap()
        XCTAssertTrue(element("signUp.submit").waitForExistence(timeout: 10), "L'écran d'inscription ne s'ouvre pas.")
        XCTAssertFalse(element("guestTour.banner").exists, "Le bandeau de la visite reste affiché après la sortie.")
    }

    // Chaque onglet s'ouvre pendant la visite, avec le bandeau, sans écran d'erreur.
    @MainActor
    func testEveryTabOpensDuringTheTour() throws {
        launch(with: "-ZakFitUITestsGuestTour")
        XCTAssertTrue(element("guestTour.banner").waitForExistence(timeout: 15), "La visite ne démarre pas.")

        for tab in ["Aujourd'hui", "Repas", "Activités", "Objectifs", "Historique"] {
            let button = app.tabBars.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 10), "Onglet « \(tab) » absent.")
            button.tap()
            XCTAssertTrue(element("guestTour.banner").waitForExistence(timeout: 10), "Bandeau absent sur « \(tab) ».")
            XCTAssertFalse(app.buttons["Réessayer"].exists, "Écran d'erreur sur « \(tab) ».")
        }
    }

    @MainActor
    private func launch(with argument: String) {
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR", argument]
        app.launch()
    }

    @MainActor
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }
}
