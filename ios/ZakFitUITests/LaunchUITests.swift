import XCTest

final class LaunchUITests: XCTestCase {
    // Sans jeton (effacé au démarrage par l'argument réservé au DEBUG), l'app s'ouvre sur l'accueil.
    @MainActor
    func testLaunchWithoutTokenShowsWelcome() {
        let app = XCUIApplication()
        app.launchArguments += ["-ZakFitUITestsResetSession"]
        app.launch()

        let createAccount = app.buttons["welcome.createAccount"]
        XCTAssertTrue(createAccount.waitForExistence(timeout: 15), "L'accueil ne s'affiche pas après un lancement sans jeton.")
        XCTAssertTrue(app.buttons["welcome.logIn"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertFalse(app.buttons["goals.logOut"].exists)
    }
}
