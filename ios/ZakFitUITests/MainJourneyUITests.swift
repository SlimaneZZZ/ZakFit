import XCTest

// Parcours principal sur la fausse session (recherche fiabilité § 4.2) : sans API, toujours actif.
// Les faux partagent leurs données : un repas ou une séance saisis se retrouvent dans le tableau de bord et l'historique.
final class MainJourneyUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    // Repas → Activités → Aujourd'hui → Historique, puis le détail du jour.
    @MainActor
    func testMealActivityDashboardHistoryJourney() throws {
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR", "-ZakFitUITestsFakeSignedInSession"]
        app.launch()

        // 0. Aujourd'hui, à l'ouverture : les kcal consommées des repas du faux.
        // Les chiffres sont cherchés par le début de leur libellé (« Consommées, 895, kcal »).
        let consumed = figure("Consommées")
        XCTAssertTrue(appeared(consumed, 15), "Le tableau de bord ne s'affiche pas.")
        let consumedAtLaunch = try kcal(of: consumed)
        let burnedAtLaunch = try kcal(of: figure("Brûlées"))
        shot("journey-0-today")

        // 1. Repas : nouveau repas, une banane, enregistré.
        select(tab("tab.meals", "Repas"))
        XCTAssertTrue(appeared(element("meals.add"), 10))
        // Une carte par repas, conteneur identifié « meals.card.<type> ».
        let mealCards = app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH 'meals.card.'"))
        XCTAssertTrue(appeared(mealCards.firstMatch, 10), "Les repas du faux ne s'affichent pas.")
        let mealCountBefore = mealCards.count
        openNewMealEditor()
        reveal(element("editor.addFood")).tap()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(appeared(searchField, 10), "Le champ de recherche n'apparaît pas.")
        focus(searchField)
        searchField.typeText("banane")
        let firstResult = element("search.result.0")
        XCTAssertTrue(appeared(firstResult, 10), "Aucun résultat pour « banane ».")
        XCTAssertTrue(firstResult.label.localizedCaseInsensitiveContains("banane"), "Résultat : \(firstResult.label)")
        firstResult.tap()
        reveal(element("detail.confirm")).tap()
        let save = element("editor.save")
        XCTAssertTrue(appeared(save, 10))
        waitUntil(save, "isEnabled == true")
        shot("journey-1-meal-editor")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), "L'éditeur de repas ne se ferme pas.")
        waitUntil(mealCards, count: mealCountBefore + 1)
        shot("journey-1-meals")

        // 2. Activités : une séance de vélo de 30 minutes, absente du faux au départ.
        select(tab("tab.activities", "Activités"))
        XCTAssertTrue(appeared(element("activities.add"), 10))
        let cyclingRows = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'activities.row' AND label CONTAINS 'Vélo loisir'")
        )
        XCTAssertTrue(appeared(element("activities.row"), 10), "Les séances du faux ne s'affichent pas.")
        XCTAssertEqual(cyclingRows.count, 0)
        element("activities.add").tap()
        let typeRow = element("activityEditor.type")
        XCTAssertTrue(appeared(typeRow, 10))
        waitUntil(typeRow, "isEnabled == true")
        typeRow.tap()
        reveal(element("activityType.01010")).tap()
        let duration = app.textFields["activityEditor.duration"].firstMatch
        XCTAssertTrue(appeared(duration, 10))
        focus(duration)
        duration.typeText("30")
        let saveActivity = element("activityEditor.save")
        waitUntil(saveActivity, "isEnabled == true")
        shot("journey-2-activity-editor")
        saveActivity.tap()
        XCTAssertTrue(saveActivity.waitForNonExistence(timeout: 10), "L'éditeur de séance ne se ferme pas.")
        XCTAssertTrue(appeared(cyclingRows.firstMatch, 10), "La séance de vélo n'apparaît pas dans la liste.")
        XCTAssertTrue(cyclingRows.firstMatch.label.contains("30"), "Séance : \(cyclingRows.firstMatch.label)")
        shot("journey-2-activities")

        // 3. Aujourd'hui : le repas et la séance ajoutés se voient (US21).
        select(tab("tab.today", "Aujourd'hui"))
        XCTAssertTrue(appeared(consumed, 10))
        let changed = NSPredicate { _, _ in
            MainActor.assumeIsolated { (try? self.kcal(of: self.figure("Consommées"))).map { $0 != consumedAtLaunch } ?? false }
        }
        let outcome = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 10)
        XCTAssertEqual(outcome, .completed, "Consommées n'a pas changé : \(consumed.label)")
        XCTAssertGreaterThan(try kcal(of: figure("Consommées")), consumedAtLaunch)
        XCTAssertGreaterThan(try kcal(of: figure("Brûlées")), burnedAtLaunch, "La séance ajoutée ne compte pas dans Brûlées.")
        shot("journey-3-today")

        // 4. Historique : la ligne d'aujourd'hui, puis son détail avec les repas du jour.
        select(tab("tab.history", "Historique"))
        let todayRow = element("history.day.\(Self.today())")
        reveal(todayRow).tap()
        XCTAssertTrue(appeared(element("dayDetail.screen"), 10), "Le détail du jour ne s'ouvre pas.")
        let dayMeals = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'dayDetail.meal.'"))
        XCTAssertTrue(appeared(dayMeals.firstMatch, 10), "Le détail du jour n'a aucun repas.")
        XCTAssertEqual(dayMeals.count, mealCountBefore + 1, "Le détail du jour ne compte pas le repas ajouté.")
        shot("journey-4-day-detail")
    }

    // Connexion sans API (FakeAuthRepository) : de l'accueil aux onglets.
    // Le mot de passe est généré à l'exécution : aucune valeur écrite en dur (règle S1).
    @MainActor
    func testLogInWithFakeAuthReachesTabs() throws {
        app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR", "-ZakFitUITestsFakeSignedOutSession"]
        app.launch()

        let logIn = element("welcome.logIn")
        XCTAssertTrue(appeared(logIn, 15), "L'accueil ne s'affiche pas sans session.")
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        logIn.tap()

        let email = app.textFields["logIn.email"].firstMatch
        XCTAssertTrue(appeared(email, 10))
        focus(email)
        email.typeText("parcours.\(UUID().uuidString.prefix(8).lowercased())@example.com")
        let password = app.secureTextFields["logIn.password"].firstMatch
        XCTAssertTrue(appeared(password, 5))
        focus(password)
        password.typeText("Essai-\(UUID().uuidString)")
        let submit = element("logIn.submit")
        waitUntil(submit, "isEnabled == true")
        submit.tap()
        dismissSavePasswordPrompt()

        XCTAssertTrue(appeared(figure("Consommées"), 15), "Les onglets ne s'affichent pas après la connexion.")
        XCTAssertTrue(tab("tab.today", "Aujourd'hui").exists)
        shot("journey-login-today")
    }

    // MARK: - Outils

    @MainActor
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    // Chiffre de la carte Calories (« Consommées, 895, kcal »), trouvé par le début de son libellé.
    @MainActor
    private func figure(_ title: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", title + ",")).firstMatch
    }

    // Bouton d'onglet : par son identifiant s'il est exposé, sinon par son libellé français.
    @MainActor
    private func tab(_ identifier: String, _ label: String) -> XCUIElement {
        let byIdentifier = app.tabBars.buttons[identifier].firstMatch
        if byIdentifier.exists { return byIdentifier }
        let byLabel = app.tabBars.buttons[label].firstMatch
        XCTAssertTrue(appeared(byLabel, 10), "Onglet introuvable : \(label)")
        return byLabel
    }

    // Menu « + » puis « Nouveau repas », repris si un toucher se perd pendant l'animation du menu.
    @MainActor
    private func openNewMealEditor() {
        let addFood = element("editor.addFood")
        for _ in 0..<3 {
            element("meals.add").tap()
            let newMeal = element("meals.add.new")
            if newMeal.waitForExistence(timeout: 5) { newMeal.tap() }
            if addFood.waitForExistence(timeout: 5) { return }
        }
        shot("journey-failure")
        XCTFail("L'éditeur de repas ne s'ouvre pas.")
    }

    // Touche l'onglet jusqu'à ce qu'il soit choisi (un toucher juste après le lancement peut être perdu).
    @MainActor
    private func select(_ tab: XCUIElement) {
        let selected = NSPredicate(format: "isSelected == true")
        for _ in 0..<4 {
            tab.tap()
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selected, object: tab)], timeout: 2) == .completed {
                return
            }
        }
        shot("journey-failure")
        XCTFail("Onglet non choisi : \(tab)")
    }

    // Kcal d'un chiffre du tableau de bord (« Consommées, 1 240, kcal ») : ses seuls chiffres.
    @MainActor
    private func kcal(of figure: XCUIElement) throws -> Int {
        try XCTUnwrap(Int(figure.label.filter(\.isWholeNumber)), "Chiffre illisible : \(figure.label)")
    }

    // Attend l'élément ; absent, une capture et l'arbre d'accessibilité (avec ZAKFIT_SHOTS) disent où le parcours s'est arrêté.
    @MainActor
    private func appeared(_ target: XCUIElement, _ timeout: TimeInterval) -> Bool {
        if target.waitForExistence(timeout: timeout) { return true }
        shot("journey-failure")
        return false
    }

    @MainActor
    @discardableResult
    private func reveal(_ target: XCUIElement) -> XCUIElement {
        XCTAssertTrue(appeared(target, 10), "Introuvable : \(target)")
        for _ in 0..<8 where !target.isHittable {
            app.swipeUp(velocity: .slow)
        }
        return target
    }

    // Touche le champ jusqu'à ce qu'il ait le clavier (le premier toucher peut tomber pendant une animation).
    @MainActor
    private func focus(_ field: XCUIElement) {
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        for _ in 0..<4 {
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: focused, object: field)], timeout: 1) == .completed {
                return
            }
            field.tap()
        }
    }

    @MainActor
    private func waitUntil(_ target: XCUIElement, _ format: String) {
        let outcome = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: target)],
            timeout: 10
        )
        XCTAssertEqual(outcome, .completed, "\(format) : \(target)")
    }

    @MainActor
    private func waitUntil(_ query: XCUIElementQuery, count: Int) {
        let predicate = NSPredicate { _, _ in MainActor.assumeIsolated { query.count == count } }
        let outcome = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 10)
        if outcome != .completed { shot("journey-failure") }
        XCTAssertEqual(outcome, .completed, "Attendu \(count), trouvé \(query.count)")
    }

    @MainActor
    private func dismissSavePasswordPrompt() {
        let prompt = app.sheets.matching(NSPredicate(format: "label BEGINSWITH 'Enregistrer le mot de passe' OR label BEGINSWITH 'Save Password'")).firstMatch
        guard prompt.waitForExistence(timeout: 3) else { return }
        prompt.buttons.matching(NSPredicate(format: "label IN %@", ["Plus tard", "Not Now"])).firstMatch.tap()
        _ = prompt.waitForNonExistence(timeout: 3)
    }

    // Jour d'aujourd'hui (AAAA-MM-JJ) au fuseau du profil du faux (Europe/Paris), comme les identifiants de l'historique.
    private static func today() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let c = calendar.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    // Capture jointe au résultat ; avec ZAKFIT_SHOTS (dossier), aussi écrite sur le disque, avec l'arbre
    // d'accessibilité si ZAKFIT_DUMP_TREE=1.
    @MainActor
    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["ZAKFIT_SHOTS"] else { return }
        let url = URL(fileURLWithPath: folder).appending(path: "\(name).png")
        try? screenshot.pngRepresentation.write(to: url)
        if environment["ZAKFIT_DUMP_TREE"] == "1" {
            try? app.debugDescription.write(to: url.deletingPathExtension().appendingPathExtension("txt"), atomically: true, encoding: .utf8)
        }
    }
}
