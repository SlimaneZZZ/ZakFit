import XCTest

// Parcours du socle contre l'API locale (oracles du lot 3). Ignoré sauf si ZAKFIT_ORACLES=1
// (xcodebuild : TEST_RUNNER_ZAKFIT_ORACLES=1). Écrit dans la base : chaque passage crée
// un compte fictif oracle.<horodatage>@example.com, à nettoyer ensuite.
// Variables facultatives : ZAKFIT_LANGUAGE (fr, en), ZAKFIT_SHOTS (dossier des captures),
// ZAKFIT_SHOT_PREFIX, ZAKFIT_API (adresse de l'API, pour le test du 429).
final class SessionOracleUITests: XCTestCase {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }
    private var app: XCUIApplication!

    // Mot de passe des comptes jetables : jamais dans le dépôt (public). Fourni par TEST_RUNNER_ZAKFIT_ORACLE_PASSWORD.
    private let password = ProcessInfo.processInfo.environment["ZAKFIT_ORACLE_PASSWORD"] ?? ""

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ZAKFIT_ORACLES"] == "1", "Oracles désactivés.")
        continueAfterFailure = false
    }

    @MainActor
    func testFullSessionFlow() throws {
        let email = "oracle.\(Int(Date().timeIntervalSince1970))@example.com"
        launch()
        signOutIfNeeded()

        // 1. Sans jeton : accueil.
        relaunch()
        XCTAssertTrue(element("welcome.createAccount").waitForExistence(timeout: 15))
        XCTAssertTrue(element("welcome.logIn").exists)
        shot("welcome")

        // 2. Email invalide : erreur à la sortie du champ, bouton désactivé, rien n'est envoyé.
        element("welcome.createAccount").tap()
        fillSignUp(["Zak", "Oracle", "zak@exemple"])
        XCTAssertFalse(element("signUp.submit").isEnabled)
        shot("signup-error")

        // Mot de passe sans chiffre et confirmation différente : erreurs de 38:417.
        fillSignUp(["Zak", "Oracle", "zak@exemple", "motdepasse", "autrechose"])
        textField("signUp.firstName").tap()
        shot("signup-errors")
        XCTAssertFalse(element("signUp.submit").isEnabled)

        // 3. Inscription valide : connexion avec l'email prérempli.
        fillSignUp(["Zak", "Oracle", email, password, password])
        dismissKeyboard()
        XCTAssertFalse(element("signUp.submit").isEnabled, "La case d'âge n'est pas cochée.")
        app.switches["signUp.adult"].tap()
        XCTAssertTrue(element("signUp.submit").isEnabled)
        element("signUp.submit").tap()
        XCTAssertTrue(element("logIn.submit").waitForExistence(timeout: 10))
        dismissSavePasswordPrompt()
        XCTAssertEqual(textField("logIn.email").value as? String, email)
        shot("login-prefilled")

        // 4. Même email une deuxième fois : 409, on reste sur l'inscription.
        element("logIn.createAccount").tap()
        fillSignUp(["Zak", "Oracle", email, password, password])
        dismissKeyboard()
        app.switches["signUp.adult"].tap()
        element("signUp.submit").tap()
        let stillOnSignUp = NSPredicate(format: "isEnabled == false")
        expectation(for: stillOnSignUp, evaluatedWith: element("signUp.submit"))
        waitForExpectations(timeout: 10)
        XCTAssertFalse(element("logIn.submit").exists)
        dismissSavePasswordPrompt()
        shot("signup-409")
        app.navigationBars.buttons.firstMatch.tap()

        // 5. Mauvais mot de passe : bandeau RG04, pas de session.
        XCTAssertTrue(element("logIn.submit").waitForExistence(timeout: 5))
        type("Mauvais2026", into: secureField("logIn.password"))
        element("logIn.submit").tap()
        let banner = element("logIn.banner").waitForExistence(timeout: 10)
        dismissSavePasswordPrompt()
        shot("login-banner")
        XCTAssertTrue(banner)

        // 6. Bonne connexion : consentement (nouveau compte).
        type(password, into: secureField("logIn.password"))
        element("logIn.submit").tap()
        XCTAssertTrue(element("consent.accept").waitForExistence(timeout: 10))
        dismissSavePasswordPrompt()
        shot("consent")

        // 7. « J'accepte » : arrivée sur les onglets.
        element("consent.accept").tap()
        let arrived = tabsAppear(timeout: 10)
        shot("tabs")
        XCTAssertTrue(arrived)

        // 8. Relance : on reste connecté.
        relaunch()
        XCTAssertTrue(tabsAppear(timeout: 15))
        XCTAssertFalse(element("logIn.submit").exists)

        // 9. Déconnexion depuis Objectifs, puis relance : plus de session.
        openGoalsTab()
        shot("goals")
        element("goals.logOut").tap()
        XCTAssertTrue(element("logIn.submit").waitForExistence(timeout: 5))
        relaunch()
        XCTAssertTrue(element("welcome.createAccount").waitForExistence(timeout: 15))

        // Feuille des textes légaux, ouverte depuis l'inscription.
        element("welcome.createAccount").tap()
        let legal = app.staticTexts["signUp.legal"]
        XCTAssertTrue(legal.waitForExistence(timeout: 5))
        legal.links.firstMatch.tap()
        XCTAssertTrue(element("legal.close").waitForExistence(timeout: 5))
        shot("legal-terms")
        app.segmentedControls.buttons.element(boundBy: 1).tap()
        shot("legal-privacy")
        element("legal.close").tap()
    }

    // 11. 31 connexions en moins d'une minute depuis la même adresse : message 429.
    @MainActor
    func testTooManyRequestsShowsItsMessage() async throws {
        let api = try XCTUnwrap(environment["ZAKFIT_API"].flatMap(URL.init(string:)), "ZAKFIT_API manque.")
        var request = URLRequest(url: api.appending(path: "/auth/login"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(#"{"email":"rate.limit@example.com","password":"Mauvais2026"}"#.utf8)
        var lastStatus = 0
        for _ in 0..<31 {
            let (_, response) = try await URLSession.shared.data(for: request)
            lastStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
            if lastStatus == 429 { break }
        }
        XCTAssertEqual(lastStatus, 429)

        launch()
        signOutIfNeeded()
        if element("welcome.logIn").waitForExistence(timeout: 5) { element("welcome.logIn").tap() }
        type("rate.limit@example.com", into: textField("logIn.email"))
        type("Mauvais2026", into: secureField("logIn.password"))
        element("logIn.submit").tap()
        XCTAssertTrue(element("logIn.banner").waitForExistence(timeout: 10))
        dismissSavePasswordPrompt()
        shot("login-429")
    }

    // Captures seules (taille de texte, iPad) : accueil, inscription, connexion.
    @MainActor
    func testCaptureAuthScreens() throws {
        launch()
        signOutIfNeeded()
        relaunch()
        XCTAssertTrue(element("welcome.createAccount").waitForExistence(timeout: 15))
        shot("welcome")
        element("welcome.createAccount").tap()
        XCTAssertTrue(textField("signUp.firstName").waitForExistence(timeout: 5))
        shot("signup")
        app.navigationBars.buttons.firstMatch.tap()
        element("welcome.logIn").tap()
        XCTAssertTrue(element("logIn.submit").waitForExistence(timeout: 5))
        shot("login")
    }

    @MainActor
    private func launch() {
        app = XCUIApplication()
        if let language = environment["ZAKFIT_LANGUAGE"] {
            app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "fr_FR"]
        }
        app.launch()
    }

    @MainActor
    private func relaunch() {
        app.terminate()
        launch()
    }

    // Ferme une session restée ouverte par un passage précédent.
    @MainActor
    private func signOutIfNeeded() {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if element("welcome.createAccount").exists || element("logIn.submit").exists { return }
            if element("consent.later").exists { element("consent.later").tap() }
            if goalsTabButton.exists {
                openGoalsTab()
                element("goals.logOut").tap()
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
    }

    @MainActor
    private func openGoalsTab() {
        goalsTabButton.tap()
        XCTAssertTrue(element("goals.logOut").waitForExistence(timeout: 5))
    }

    // Sur iPhone, la barre d'onglets est en bas ; sur iPad, elle flotte en haut : on cherche le bouton par son nom.
    @MainActor
    private var goalsTabButton: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label IN %@", ["Objectifs", "Goals"])).firstMatch
    }

    @MainActor
    private func tabsAppear(timeout: TimeInterval) -> Bool {
        goalsTabButton.waitForExistence(timeout: timeout)
    }

    @MainActor
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func textField(_ identifier: String) -> XCUIElement {
        app.textFields[identifier].firstMatch
    }

    @MainActor
    private func secureField(_ identifier: String) -> XCUIElement {
        // Quand iOS remplit un mot de passe robuste, le champ sécurisé devient un champ de texte.
        element(identifier)
    }

    @MainActor
    private func type(_ text: String, into field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Champ introuvable : \(field)")
        revealAboveKeyboard(field)
        field.tap()
        closeStrongPasswordPanel(for: field)
        field.typeText(text)
    }

    @MainActor
    private func replace(_ field: XCUIElement, with text: String) {
        if !field.waitForExistence(timeout: 3), let folder = environment["ZAKFIT_SHOTS"] {
            try? app.debugDescription.write(toFile: folder + "/lot3-missing-field.txt", atomically: true, encoding: .utf8)
        }
        revealAboveKeyboard(field)
        field.tap()
        closeStrongPasswordPanel(for: field)
        let current = (field.value as? String) ?? ""
        let length = field.elementType == .secureTextField ? 40 : current.count
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: length))
        field.typeText(text)
    }

    // Remplit l'inscription dans l'ordre en passant au champ suivant par la touche Retour (onSubmit).
    // Le dernier champ rempli quitte le focus par un Retour, ce qui déclenche sa validation.
    @MainActor
    private func fillSignUp(_ values: [String]) {
        let fields = [
            textField("signUp.firstName"), textField("signUp.lastName"), textField("signUp.email"),
            secureField("signUp.password"), secureField("signUp.passwordConfirmation"),
        ]
        XCTAssertTrue(fields[0].waitForExistence(timeout: 5))
        fields[0].tap()
        for (field, value) in zip(fields, values) {
            closeStrongPasswordPanel(for: field)
            let isPassword = field.identifier.hasPrefix("signUp.password")
            let current = isPassword ? 40 : ((field.value as? String)?.count ?? 0) + 2
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current))
            field.typeText(value + "\n")
        }
    }

    // Le clavier et sa barre de suggestions couvrent le bas de l'écran : on fait défiler le formulaire.
    @MainActor
    private func revealAboveKeyboard(_ field: XCUIElement) {
        for _ in 0..<3 {
            let keyboard = app.keyboards.firstMatch
            guard keyboard.exists, field.frame.maxY > keyboard.frame.minY - 60 else { return }
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
        }
    }

    // Sur un champ de nouveau mot de passe, iOS propose un mot de passe robuste à la place du clavier.
    @MainActor
    private func closeStrongPasswordPanel(for field: XCUIElement) {
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        for _ in 0..<3 {
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: focused, object: field)], timeout: 1.5) == .completed,
               app.keyboards.firstMatch.exists {
                return
            }
            let labels = ["Fermer", "Close", "Choisir mon mot de passe", "Choose My Own Password"]
            let close = app.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
            if close.exists { close.tap() }
            if !field.exists, let folder = environment["ZAKFIT_SHOTS"] {
                try? app.debugDescription.write(toFile: folder + "/lot3-field-gone.txt", atomically: true, encoding: .utf8)
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder + "/lot3-field-gone.png"))
            }
            field.tap()
        }
        if let folder = environment["ZAKFIT_SHOTS"] {
            try? app.debugDescription.write(toFile: folder + "/lot3-no-keyboard.txt", atomically: true, encoding: .utf8)
        }
        XCTFail("Le champ n'a pas le clavier : \(field)")
    }

    // Après une inscription ou une connexion, iOS propose d'enregistrer le mot de passe : on refuse.
    @MainActor
    private func dismissSavePasswordPrompt() {
        let prompt = app.sheets.matching(NSPredicate(format: "label BEGINSWITH 'Enregistrer le mot de passe' OR label BEGINSWITH 'Save Password'")).firstMatch
        guard prompt.waitForExistence(timeout: 4) else { return }
        prompt.buttons.matching(NSPredicate(format: "label IN %@", ["Plus tard", "Not Now"])).firstMatch.tap()
        _ = prompt.waitForNonExistence(timeout: 3)
    }

    @MainActor
    private func dismissKeyboard() {
        if app.keyboards.firstMatch.exists {
            app.swipeDown(velocity: .fast)
            if app.keyboards.firstMatch.exists, app.keyboards.buttons["Return"].exists {
                app.keyboards.buttons["Return"].tap()
            }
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
        let prefix = environment["ZAKFIT_SHOT_PREFIX"] ?? "lot3"
        let url = URL(fileURLWithPath: folder).appending(path: "\(prefix)-\(name).png")
        try? screenshot.pngRepresentation.write(to: url)
        if environment["ZAKFIT_DUMP_TREE"] == "1" {
            try? app.debugDescription.write(to: url.deletingPathExtension().appendingPathExtension("txt"), atomically: true, encoding: .utf8)
        }
    }
}
