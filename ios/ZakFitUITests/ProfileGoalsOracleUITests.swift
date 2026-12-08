import XCTest

// Parcours du lot B (Objectifs, questionnaire, pesées, rappels, accord santé, suppression du compte)
// contre l'API locale. Ignoré sauf si ZAKFIT_ORACLES=1 (xcodebuild : TEST_RUNNER_ZAKFIT_ORACLES=1).
// Chaque passage crée par l'API un compte fictif oracle.j3b.<horodatage>@example.com et le supprime
// à la fin depuis l'app. Variables : ZAKFIT_API (obligatoire), ZAKFIT_SHOTS, ZAKFIT_SHOT_PREFIX.
final class ProfileGoalsOracleUITests: XCTestCase {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }
    private var app: XCUIApplication!

    // Mot de passe des comptes jetables : jamais dans le dépôt (public). Fourni par TEST_RUNNER_ZAKFIT_ORACLE_PASSWORD.
    private let password = ProcessInfo.processInfo.environment["ZAKFIT_ORACLE_PASSWORD"] ?? ""

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ZAKFIT_ORACLES"] == "1", "Oracles désactivés.")
        continueAfterFailure = false
    }

    @MainActor
    func testProfileGoalsFlow() async throws {
        let api = try XCTUnwrap(environment["ZAKFIT_API"].flatMap(URL.init(string:)), "ZAKFIT_API manque.")
        let email = "oracle.j3b.\(Int(Date().timeIntervalSince1970))ui@example.com"
        let apiToken = try await register(email: email, api: api)

        launch()
        signOutIfNeeded()

        // 1. Connexion, accord santé : le questionnaire s'ouvre (20:208).
        if element("welcome.logIn").waitForExistence(timeout: 10) { element("welcome.logIn").tap() }
        replace(app.textFields["logIn.email"].firstMatch, with: email)
        type(password, into: element("logIn.password"))
        element("logIn.submit").tap()
        XCTAssertTrue(element("consent.accept").waitForExistence(timeout: 10))
        dismissSavePasswordPrompt()
        element("consent.accept").tap()
        // Le toucher peut tomber pendant la fermeture de la feuille « Enregistrer le mot de passe » : on retouche.
        if !element("questionnaire.birthYear").waitForExistence(timeout: 10), element("consent.accept").exists {
            dismissSavePasswordPrompt()
            element("consent.accept").tap()
        }
        XCTAssertTrue(element("questionnaire.birthYear").waitForExistence(timeout: 15))
        shot("q1-profile")

        // 2. Profil : 1994, Homme, 180 cm, 86,4 kg.
        type("1994", into: app.textFields["questionnaire.birthYear"].firstMatch)
        app.buttons["Homme"].firstMatch.tap()
        type("180", into: app.textFields["questionnaire.height"].firstMatch)
        type("86,4", into: app.textFields["questionnaire.weight"].firstMatch)
        dismissKeyboard()
        shot("q1-profile-filled")
        tapContinue()

        // 3. Activité : Modéré, Perte (21:199).
        XCTAssertTrue(element("questionnaire.level.moderate").waitForExistence(timeout: 5))
        element("questionnaire.level.moderate").tap()
        app.buttons["Perte"].firstMatch.tap()
        shot("q2-activity")
        tapContinue()

        // 4. Régime (21:276) : valeurs par défaut.
        XCTAssertTrue(element("questionnaire.meat.standard").waitForExistence(timeout: 5))
        shot("q3-diet")
        tapContinue()

        // 5. Objectif calculé (22:286) : 2 440 kcal, dépense de repos 1 834 kcal.
        let effective = element("goal.effectiveKcal")
        XCTAssertTrue(effective.waitForExistence(timeout: 10))
        XCTAssertTrue(effective.label.contains("440"), "Objectif affiché : \(effective.label)")
        XCTAssertTrue(element("goal.restingKcal").label.contains("834"), "Repos affiché : \(element("goal.restingKcal").label)")
        shot("q4-goal")
        tapContinue()

        // 6. Permissions (22:431) : on termine sans rien demander au système.
        XCTAssertTrue(element("questionnaire.notifications").waitForExistence(timeout: 10))
        shot("q5-permissions")
        tapContinue()

        // 7. Objectifs (28:696) : « Calculé », 2 440 kcal.
        XCTAssertTrue(goalsTabButton.waitForExistence(timeout: 10))
        goalsTabButton.tap()
        let mode = element("goals.calorieMode")
        XCTAssertTrue(mode.waitForExistence(timeout: 10))
        XCTAssertTrue(mode.label.contains("Calculé"), "Mode affiché : \(mode.label)")
        XCTAssertTrue(element("goals.calorieKcal").label.contains("440"), "Objectif affiché : \(element("goals.calorieKcal").label)")
        shot("goals")

        // 8. Poids (39:1016) : deuxième pesée du jour, confirmation, remplacement.
        reveal(element("goals.weight")).tap()
        XCTAssertTrue(element("weight.add").waitForExistence(timeout: 10))
        shot("weight")
        element("weight.add").tap()
        type("85,7", into: app.textFields["weight.entry"].firstMatch)
        element("weight.save").tap()
        let replaceButton = element("weight.confirmReplace")
        XCTAssertTrue(replaceButton.waitForExistence(timeout: 10), "Pas de confirmation de remplacement.")
        shot("weight-replace")
        replaceButton.tap()
        XCTAssertTrue(element("weight.add").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '85,7'")).firstMatch.waitForExistence(timeout: 5))
        shot("weight-replaced")
        goBack()

        // 9. Rappels (39:1233) : la motivation passe à non.
        reveal(element("goals.reminders")).tap()
        let motivation = app.switches["reminders.motivation"].firstMatch
        XCTAssertTrue(motivation.waitForExistence(timeout: 10))
        shot("reminders")
        XCTAssertEqual(motivation.value as? String, "1")
        if motivation.switches.firstMatch.exists { motivation.switches.firstMatch.tap() } else { motivation.tap() }
        expectValue("0", of: motivation)
        shot("reminders-off")
        goBack()

        // 10. Données de santé (40:1094) : retrait de l'accord, l'objectif passe en saisi.
        reveal(element("goals.healthData")).tap()
        XCTAssertTrue(element("healthData.withdraw").waitForExistence(timeout: 10))
        shot("health-data")
        reveal(element("healthData.withdraw")).tap()
        let confirm = app.alerts.buttons["Retirer mon accord"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        shot("health-data-confirm")
        confirm.tap()
        XCTAssertTrue(element("healthData.inactive").waitForExistence(timeout: 10))
        shot("health-data-withdrawn")
        goBack()
        let manualMode = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'goals.calorieMode' AND label CONTAINS 'Saisi'")).firstMatch
        XCTAssertTrue(manualMode.waitForExistence(timeout: 10), "Mode affiché : \(element("goals.calorieMode").label)")
        shot("goals-manual")

        // 11. Suppression (40:1157) : mauvais mot de passe, message, la session continue.
        reveal(element("goals.deleteAccount")).tap()
        XCTAssertTrue(element("deleteAccount.password").waitForExistence(timeout: 10))
        shot("delete")
        type("Mauvais2026", into: element("deleteAccount.password"))
        dismissKeyboard()
        reveal(element("deleteAccount.confirm")).tap()
        // Le message sous le champ est lu par VoiceOver comme indice du champ (LabeledField), pas comme texte :
        // on vérifie que l'écran reste ouvert une fois l'appel fini, et la capture montre le message.
        let enabled = NSPredicate(format: "isEnabled == true")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: element("deleteAccount.confirm"))], timeout: 10), .completed)
        try await Task.sleep(for: .seconds(2))
        XCTAssertTrue(element("deleteAccount.password").exists)
        XCTAssertFalse(element("welcome.createAccount").exists)
        shot("delete-wrong-password")

        // Bon mot de passe : retour à l'accueil, l'ancien jeton est refusé (401).
        replace(element("deleteAccount.password"), with: password)
        dismissKeyboard()
        dismissSavePasswordPrompt()
        reveal(element("deleteAccount.confirm")).tap()
        XCTAssertTrue(element("welcome.createAccount").waitForExistence(timeout: 15))
        dismissSavePasswordPrompt()
        shot("deleted-welcome")
        let status = try await profileStatus(token: apiToken, api: api)
        XCTAssertEqual(status, 401)
    }

    // Captures seules, sur les faux dépôts (sans API ni saisie) : pour le mode sombre et le texte XXL.
    @MainActor
    func testCaptureProfileScreensWithFakes() throws {
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR", "-ZakFitUITestsFakeSignedInSession"]
        app.launch()
        XCTAssertTrue(goalsTabButton.waitForExistence(timeout: 15))
        goalsTabButton.tap()
        XCTAssertTrue(element("goals.weight").waitForExistence(timeout: 10))
        shot("fake-goals")
        app.swipeUp(velocity: .slow)
        shot("fake-goals-bottom")
        app.swipeDown(velocity: .fast)
        for (row, ready, name) in [
            ("goals.weight", "weight.add", "fake-weight"),
            ("goals.reminders", "reminders.motivation", "fake-reminders"),
            ("goals.healthData", "healthData.withdraw", "fake-health-data"),
            ("goals.deleteAccount", "deleteAccount.password", "fake-delete"),
        ] {
            reveal(element(row)).tap()
            XCTAssertTrue(element(ready).waitForExistence(timeout: 10), "Écran \(name) absent.")
            shot(name)
            goBack()
            XCTAssertTrue(element("goals.weight").waitForExistence(timeout: 10))
        }
    }

    // MARK: API

    @MainActor
    private func register(email: String, api: URL) async throws -> String {
        let register: [String: Any] = [
            "firstName": "Jtroisb", "lastName": "Oracle", "email": email, "password": password,
            "passwordConfirmation": password, "adultDeclared": true, "timeZone": "Europe/Paris",
        ]
        let (_, registered) = try await post(api.appending(path: "/auth/register"), body: register)
        XCTAssertTrue([200, 201].contains(registered))
        let login: [String: Any] = ["email": email, "password": password, "timeZone": "Europe/Paris"]
        let (data, loggedIn) = try await post(api.appending(path: "/auth/login"), body: login)
        XCTAssertEqual(loggedIn, 200)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return try XCTUnwrap(object?["token"] as? String)
    }

    @MainActor
    private func post(_ url: URL, body: [String: Any]) async throws -> (Data, Int) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    @MainActor
    private func profileStatus(token: String, api: URL) async throws -> Int {
        var request = URLRequest(url: api.appending(path: "/appios/profile"))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    // MARK: Interface

    @MainActor
    private func launch() {
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launch()
    }

    @MainActor
    private func signOutIfNeeded() {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if element("welcome.createAccount").exists || element("logIn.submit").exists { return }
            if element("consent.later").exists { element("consent.later").tap() }
            if element("questionnaire.later").exists { element("questionnaire.later").tap() }
            if goalsTabButton.exists {
                goalsTabButton.tap()
                reveal(element("goals.logOut")).tap()
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
    }

    @MainActor
    private var goalsTabButton: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label IN %@", ["Objectifs", "Goals"])).firstMatch
    }

    @MainActor
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func tapContinue() {
        let button = element("questionnaire.continue")
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        let enabled = NSPredicate(format: "isEnabled == true")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: button)], timeout: 10), .completed)
        reveal(button).tap()
    }

    // Fait défiler l'écran jusqu'à ce que l'élément soit touchable.
    @MainActor
    @discardableResult
    private func reveal(_ target: XCUIElement) -> XCUIElement {
        XCTAssertTrue(target.waitForExistence(timeout: 10), "Introuvable : \(target)")
        for _ in 0..<8 where !target.isHittable {
            app.swipeUp(velocity: .slow)
        }
        return target
    }

    @MainActor
    private func goBack() {
        app.navigationBars.buttons.firstMatch.tap()
    }

    @MainActor
    private func expectValue(_ value: String, of target: XCUIElement) {
        let predicate = NSPredicate(format: "value == %@", value)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: target)], timeout: 10), .completed)
    }

    @MainActor
    private func type(_ text: String, into field: XCUIElement) {
        focusField(field)
        field.typeText(text)
    }

    // Touche le champ jusqu'à ce qu'il ait le clavier (le premier toucher peut tomber pendant une animation).
    @MainActor
    private func focusField(_ field: XCUIElement) {
        reveal(field)
        let hittable = NSPredicate(format: "isHittable == true")
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hittable, object: field)], timeout: 5)
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        for attempt in 0..<4 {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: attempt == 0 ? 0.7 : 0.85)).tap()
            closeStrongPasswordPanel()
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: focused, object: field)], timeout: 2) == .completed { return }
        }
    }

    @MainActor
    private func replace(_ field: XCUIElement, with text: String) {
        focusField(field)
        let current = (field.value as? String) ?? ""
        let length = field.elementType == .secureTextField ? 40 : current.count + 2
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: length))
        field.typeText(text)
    }

    @MainActor
    private func closeStrongPasswordPanel() {
        let labels = ["Fermer", "Close", "Choisir mon mot de passe", "Choose My Own Password"]
        let close = app.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
        if close.waitForExistence(timeout: 0.5) { close.tap() }
    }

    @MainActor
    private func dismissSavePasswordPrompt() {
        let prompt = app.sheets.matching(NSPredicate(format: "label BEGINSWITH 'Enregistrer le mot de passe' OR label BEGINSWITH 'Save Password'")).firstMatch
        guard prompt.waitForExistence(timeout: 3) else { return }
        prompt.buttons.matching(NSPredicate(format: "label IN %@", ["Plus tard", "Not Now"])).firstMatch.tap()
        _ = prompt.waitForNonExistence(timeout: 3)
    }

    @MainActor
    private func dismissKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        app.swipeDown(velocity: .fast)
        if app.keyboards.firstMatch.exists {
            // Touche le titre de l'écran : le champ perd le focus.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18)).tap()
        }
    }

    @MainActor
    private func shot(_ name: String) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = environment["ZAKFIT_SHOTS"] else { return }
        let prefix = environment["ZAKFIT_SHOT_PREFIX"] ?? "lotB"
        try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appending(path: "\(prefix)-\(name).png"))
    }
}
