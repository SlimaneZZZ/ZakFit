import XCTest

// Compte bloqué contre l'API locale : la connexion affiche la date de fin du blocage (code account_blocked).
// Ignoré sauf si ZAKFIT_BLOCKED_EMAIL et ZAKFIT_BLOCKED_PASSWORD sont fournis (xcodebuild : TEST_RUNNER_…),
// pour un compte jetable bloqué à la main dans la base. Capture dans ZAKFIT_SHOTS si fourni.
final class BlockedAccountOracleUITests: XCTestCase {
    @MainActor
    func testBlockedAccountShowsTheEndOfTheBlock() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let email = environment["ZAKFIT_BLOCKED_EMAIL"], let password = environment["ZAKFIT_BLOCKED_PASSWORD"] else {
            throw XCTSkip("Compte bloqué non fourni.")
        }
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR", "-ZakFitUITestsResetSession"]
        app.launch()

        let logIn = app.descendants(matching: .any)["welcome.logIn"].firstMatch
        XCTAssertTrue(logIn.waitForExistence(timeout: 15))
        logIn.tap()
        let emailField = app.textFields["logIn.email"].firstMatch
        XCTAssertTrue(emailField.waitForExistence(timeout: 5))
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.descendants(matching: .any)["logIn.password"].firstMatch
        passwordField.tap()
        passwordField.typeText(password)
        app.descendants(matching: .any)["logIn.submit"].firstMatch.tap()

        let message = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "bloqué")).firstMatch
        let shown = message.waitForExistence(timeout: 10)
        if let folder = environment["ZAKFIT_SHOTS"] {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder + "/compte-bloque.png"))
            try? app.debugDescription.write(toFile: folder + "/compte-bloque.txt", atomically: true, encoding: .utf8)
        }
        XCTAssertTrue(shown, "Aucun message de blocage affiché.")
        XCTAssertTrue(message.label.contains("16/12/2026"), "Date de fin absente : \(message.label)")
    }
}
