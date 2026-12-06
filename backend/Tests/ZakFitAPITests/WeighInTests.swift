import Fluent
import Foundation
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests du lot B, pesées et énergie active (contrat memoire-claude/a-faire/contrat-objectifs-admin-2026-12-04.md).
// Ils font partie de la suite « Socle avec base de test ».
extension ZakFitAPITests {
    /// Pesée importée puis supprimée par l'utilisateur (ignorée, sans poids), avec un identifiant Santé connu
    func addIgnoredWeighIn(_ app: Application, user: User, day: String, healthUUID: UUID) async throws {
        try await (app.db as! any SQLDatabase).raw("""
            INSERT INTO weigh_in (id_weigh_in, weighed_on, weight_kg, source, health_uuid, is_ignored, created_at, id_user)
            VALUES (\(bind: UUID()), \(bind: LocalDate(day)!), NULL, 'health', \(bind: healthUUID), TRUE, \(bind: Self.now), \(bind: try user.requireID()))
            """).run()
    }

    func weighIns(_ app: Application, token t: String, _ query: String = "") async throws -> [WeighInResponseDTO] {
        let res = try await call(app, .GET, "appios/weigh-ins\(query)", token: t)
        #expect(res.status == .ok, "\(query) \(res.body.string)")
        return try res.content.decode([WeighInResponseDTO].self)
    }

    // MARK: - Pesées saisies (RG13, RG39)

    @Test("Pesée : 30-300 kg, jour non futur, une par jour (409, remplacement confirmé 200, jour ignoré 201), identifiant Santé unique")
    func weighInCreationRules() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "pesees@example.com")
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)

            let first = try await weighIn(app, token: t, "2026-12-02", "70.004")
            #expect(first.status == .created)
            let created = try first.content.decode(WeighInResponseDTO.self)
            // Arrondi de stockage à 2 décimales, après le contrôle des bornes
            #expect(created.weighedOn.description == "2026-12-02" && created.weightKg == dec("70") && created.source == .manual)
            #expect(created.healthUUID == nil && created.createdAt == Self.now)
            #expect(first.body.string.contains(#""healthUUID":null"#))

            let taken = try await weighIn(app, token: t, "2026-12-02", "71")
            #expect(taken.status == .conflict && reason(taken) == WeighInsError.dayTaken.reason)
            #expect(try await weighIn(app, token: t, "2026-12-02", "71", extra: #","replaceExisting":false"#).status == .conflict)
            let replaced = try await weighIn(app, token: t, "2026-12-02", "71.5", extra: #","replaceExisting":true"#)
            #expect(replaced.status == .ok)
            #expect(try replaced.content.decode(WeighInResponseDTO.self).weightKg == dec("71.5"))
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: try user.requireID())") == 1)

            // Bornes sur la valeur reçue, et jour futur dans le fuseau du compte (3/12 à Paris)
            let refused: [(String, String, WeighInsError)] = [
                ("2026-12-01", "29.99", .invalidWeight), ("2026-12-01", "300.001", .invalidWeight),
                ("2026-12-01", "29.999", .invalidWeight), ("2026-12-03", "70", .futureDay),
            ]
            for (day, kg, error) in refused {
                let res = try await weighIn(app, token: t, day, kg)
                #expect(res.status == .badRequest && reason(res) == error.reason, "\(day) \(kg)")
            }
            #expect(try await weighIn(app, token: t, "2026-12-01", "300").status == .created)
            #expect(try await weighIn(app, token: t, "2026-11-30", "30").status == .created)
            #expect(try await call(app, .POST, "appios/weigh-ins", #"{"weighedOn":"2026-02-30","weightKg":70}"#, token: t).status == .badRequest)

            // Jour d'une pesée importée ignorée : remplacée sans confirmation (201)
            try await addIgnoredWeighIn(app, user: user, day: "2026-11-20", healthUUID: UUID())
            let overIgnored = try await weighIn(app, token: t, "2026-11-20", "72")
            #expect(overIgnored.status == .created)
            let row = try await (app.db as! any SQLDatabase).raw("""
                SELECT source, is_ignored, health_uuid FROM weigh_in WHERE id_user = \(bind: try user.requireID()) AND weighed_on = '2026-11-20'
                """).first()
            #expect(try row?.decode(column: "source", as: String.self) == "manual")
            #expect(try row?.decode(column: "is_ignored", as: Bool.self) == false)

            // Identifiant Santé écrit par ZakFit : une seule pesée du compte le porte
            let written = UUID()
            #expect(try await weighIn(app, token: t, "2026-11-25", "70", extra: #","healthUUID":"\#(written)""#).status == .created)
            let reused = try await weighIn(app, token: t, "2026-11-26", "70", extra: #","healthUUID":"\#(written)""#)
            #expect(reused.status == .conflict && reason(reused) == WeighInsError.healthUUIDTaken.reason)
            // Remplacer la pesée du jour qui le porte reste possible
            #expect(try await weighIn(app, token: t, "2026-11-25", "69", extra: #","healthUUID":"\#(written)","replaceExisting":true"#).status == .ok)
            // Un autre compte peut porter le même identifiant (RG09 : on ne compare qu'aux pesées du compte)
            let other = try await makeUser(app, email: "autre-pesees@example.com")
            let ot = try token(app, for: other)
            try await grantConsent(app, token: ot)
            #expect(try await weighIn(app, token: ot, "2026-11-25", "80", extra: #","healthUUID":"\#(written)""#).status == .created)
        }
    }

    @Test("Liste des pesées : 30 derniers jours par défaut, ordre croissant, sans les ignorées ni celles d'un autre ; suppression et RG09")
    func weighInListAndDelete() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "courbe@example.com")
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            for (day, kg) in [("2026-11-02", "75"), ("2026-11-03", "74.5"), ("2026-12-02", "73"), ("2026-11-20", "74")] {
                try await addWeighIn(app, user: user, day: day, kg: kg)
            }
            try await addIgnoredWeighIn(app, user: user, day: "2026-11-21", healthUUID: UUID())
            let other = try await makeUser(app, email: "autre-courbe@example.com")
            let ot = try token(app, for: other)
            try await grantConsent(app, token: ot)
            let othersWeighIn = try await weighIn(app, token: ot, "2026-11-22", "90").content.decode(WeighInResponseDTO.self)

            // Du 3/11 au 2/12 : 30 jours, aujourd'hui compris
            #expect(try await weighIns(app, token: t).map(\.weighedOn.description) == ["2026-11-03", "2026-11-20", "2026-12-02"])
            #expect(try await weighIns(app, token: t, "?from=2026-11-01&to=2026-11-20").map(\.weightKg) == [dec("75"), dec("74.5"), dec("74")])
            #expect(try await weighIns(app, token: t, "?from=2026-11-20").count == 2)
            #expect(try await weighIns(app, token: t, "?to=2026-11-19").map(\.weighedOn.description) == ["2026-11-02", "2026-11-03"])
            #expect(try await weighIns(app, token: t, "?from=2025-12-02&to=2026-12-02").count == 4)
            for bad in ["?from=2025-12-01&to=2026-12-02", "?from=2026-12-02&to=2026-12-01", "?from=2026-13-01"] {
                #expect(try await call(app, .GET, "appios/weigh-ins\(bad)", token: t).status == .badRequest, "\(bad)")
            }

            // RG09 : la pesée d'un autre répond 404, et n'est pas touchée
            #expect(try await call(app, .DELETE, "appios/weigh-ins/\(othersWeighIn.id)", token: t).status == .notFound)
            #expect(try await weighIns(app, token: ot).count == 1)
            #expect(try await call(app, .DELETE, "appios/weigh-ins/abc", token: t).status == .badRequest)

            // Pesée saisie : supprimée
            let manual = try #require(try await weighIns(app, token: t).first { $0.weighedOn.description == "2026-11-20" })
            #expect(try await call(app, .DELETE, "appios/weigh-ins/\(manual.id)", token: t).status == .noContent)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM weigh_in WHERE id_weigh_in = \(bind: manual.id)") == 0)
            #expect(try await call(app, .DELETE, "appios/weigh-ins/\(manual.id)", token: t).status == .notFound)

            // Pesée importée : marquée ignorée, poids effacé, plus renvoyée, et ne revient pas à l'import
            let healthUUID = UUID()
            let imported = try await call(app, .POST, "appios/weigh-ins/import",
                                          #"{"weighIns":[{"healthUUID":"\#(healthUUID)","weighedOn":"2026-11-28","weightKg":73.6}]}"#, token: t)
            #expect(try imported.content.decode(WeighInImportResultDTO.self).imported == 1)
            let health = try #require(try await weighIns(app, token: t).first { $0.source == .health })
            #expect(health.healthUUID == healthUUID && health.weightKg == dec("73.6"))
            #expect(try await call(app, .DELETE, "appios/weigh-ins/\(health.id)", token: t).status == .noContent)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM weigh_in WHERE id_weigh_in = \(bind: health.id) AND is_ignored AND weight_kg IS NULL") == 1)
            #expect(!(try await weighIns(app, token: t).contains { $0.id == health.id }))
            #expect(try await call(app, .DELETE, "appios/weigh-ins/\(health.id)", token: t).status == .notFound)
            let again = try await call(app, .POST, "appios/weigh-ins/import",
                                       #"{"weighIns":[{"healthUUID":"\#(healthUUID)","weighedOn":"2026-11-28","weightKg":73.6}]}"#, token: t)
            #expect(try again.content.decode(WeighInImportResultDTO.self).skippedIgnored == 1)
            // Le poids du profil redevient celui de la pesée précédente
            #expect(try await WeighInService.currentWeight(userID: try user.requireID(), on: app.db) == dec("73"))
        }
    }

    // MARK: - Import de Santé (RG33, RG39)

    @Test("Import de pesées : ordre des contrôles, doublons du lot, refus, identifiant Santé comparé au seul compte (RG09)")
    func weighInImport() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "import-pesees@example.com")
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            let own = UUID(), ignored = UUID(), imported = UUID(), otherOwn = UUID()
            #expect(try await weighIn(app, token: t, "2026-11-10", "80", extra: #","healthUUID":"\#(own)""#).status == .created)
            try await addIgnoredWeighIn(app, user: user, day: "2026-11-03", healthUUID: ignored)
            let first = try await call(app, .POST, "appios/weigh-ins/import",
                                       #"{"weighIns":[{"healthUUID":"\#(imported)","weighedOn":"2026-11-15","weightKg":80}]}"#, token: t)
            #expect(try first.content.decode(WeighInImportResultDTO.self).imported == 1)
            // L'objet écrit par ZakFit pour un autre compte n'est pas « écrit par ZakFit » pour celui-ci
            let other = try await makeUser(app, email: "autre-import@example.com")
            let ot = try token(app, for: other)
            try await grantConsent(app, token: ot)
            #expect(try await weighIn(app, token: ot, "2026-11-12", "90", extra: #","healthUUID":"\#(otherOwn)""#).status == .created)

            let updatedUUID = UUID(), newUUID = UUID()
            let items = [
                #"{"healthUUID":"\#(own)","weighedOn":"2026-11-11","weightKg":80}"#,          // écrite par ZakFit
                #"{"healthUUID":"\#(UUID())","weighedOn":"2026-11-03","weightKg":80}"#,      // jour ignoré
                #"{"healthUUID":"\#(ignored)","weighedOn":"2026-11-04","weightKg":80}"#,     // identifiant ignoré
                #"{"healthUUID":"\#(UUID())","weighedOn":"2026-11-10","weightKg":80}"#,      // jour saisi
                #"{"healthUUID":"\#(imported)","weighedOn":"2026-11-15","weightKg":80.00}"#, // déjà importée, identique
                #"{"healthUUID":"\#(updatedUUID)","weighedOn":"2026-11-15","weightKg":81}"#, // même jour, autre objet : mise à jour
                #"{"healthUUID":"\#(UUID())","weighedOn":"2026-11-16","weightKg":29.5}"#,    // poids hors bornes
                #"{"healthUUID":"\#(UUID())","weighedOn":"2026-12-03","weightKg":80}"#,      // jour futur
                #"{"healthUUID":"abc","weighedOn":"2026-11-17","weightKg":80}"#,             // identifiant illisible
                #"{"healthUUID":"\#(UUID())","weighedOn":"2026-11-18","weightKg":"lourd"}"#, // poids illisible
                #"{"healthUUID":"\#(otherOwn)","weighedOn":"2026-11-19","weightKg":80}"#,    // objet d'un autre compte : importée
                #"{"healthUUID":"\#(newUUID)","weighedOn":"2026-11-20","weightKg":82.456}"#, // importée, arrondie
                #"{"healthUUID":"\#(UUID())","weighedOn":"2026-11-20","weightKg":83}"#,      // même jour dans le lot : doublon
            ]
            let res = try await call(app, .POST, "appios/weigh-ins/import", #"{"weighIns":[\#(items.joined(separator: ","))]}"#, token: t)
            #expect(res.status == .ok, "\(res.body.string)")
            let result = try res.content.decode(WeighInImportResultDTO.self)
            #expect(result.received == 13 && result.imported == 2 && result.updated == 1)
            #expect(result.skippedOwnSource == 1 && result.skippedIgnored == 2 && result.skippedManualSameDay == 1)
            #expect(result.skippedDuplicates == 2)
            #expect(result.rejected.count == 4)
            #expect(result.rejected.map(\.reference).contains("2026-11-17"))
            #expect(result.rejected.contains { $0.reason == WeighInsError.invalidWeight.reason })
            #expect(result.rejected.contains { $0.reason == WeighInsError.futureDay.reason })

            let list = try await weighIns(app, token: t, "?from=2026-11-01&to=2026-12-02")
            let byDay = Dictionary(uniqueKeysWithValues: list.map { ($0.weighedOn.description, $0) })
            #expect(byDay["2026-11-15"]?.healthUUID == updatedUUID && byDay["2026-11-15"]?.weightKg == dec("81"))
            #expect(byDay["2026-11-20"]?.weightKg == dec("82.46") && byDay["2026-11-20"]?.source == .health)
            #expect(byDay["2026-11-19"]?.healthUUID == otherOwn)
            #expect(byDay["2026-11-03"] == nil && byDay["2026-11-04"] == nil)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: try user.requireID()) AND weighed_on = '2026-11-03' AND is_ignored") == 1)
            // L'autre compte n'a rien reçu
            #expect(try await weighIns(app, token: ot, "?from=2026-11-01").count == 1)

            // Taille du lot
            #expect(try await call(app, .POST, "appios/weigh-ins/import", #"{"weighIns":[]}"#, token: t).status == .badRequest)
            let tooMany = (0..<501).map { _ in #"{"healthUUID":"\#(UUID())","weighedOn":"2026-11-01","weightKg":80}"# }
            let big = try await call(app, .POST, "appios/weigh-ins/import", #"{"weighIns":[\#(tooMany.joined(separator: ","))]}"#, token: t)
            #expect(big.status == .badRequest && reason(big) == WeighInsError.invalidImportSize.reason)
        }
    }

    // MARK: - Énergie active (RG40)

    @Test("Énergie active : import créé ou remplacé, refus, jour courant par défaut, plage, compte seul")
    func activeEnergy() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "energie@example.com")
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            func days(_ query: String = "") async throws -> [DailyActiveEnergyResponseDTO] {
                let res = try await call(app, .GET, "appios/active-energy-days\(query)", token: t)
                #expect(res.status == .ok, "\(query) \(res.body.string)")
                return try res.content.decode([DailyActiveEnergyResponseDTO].self)
            }
            func importDays(_ items: [String]) async throws -> ActiveEnergyImportResultDTO {
                let res = try await call(app, .POST, "appios/active-energy-days/import", #"{"days":[\#(items.joined(separator: ","))]}"#, token: t)
                #expect(res.status == .ok, "\(res.body.string)")
                return try res.content.decode(ActiveEnergyImportResultDTO.self)
            }
            let first = try await importDays([#"{"day":"2026-11-26","kcal":620.5}"#, #"{"day":"2026-11-27","kcal":512.4}"#])
            #expect(first.received == 2 && first.imported == 2 && first.updated == 0 && first.rejected.isEmpty)

            app.clock = FixedClock(instant: Self.now.addingTimeInterval(3600))
            let second = try await importDays([
                #"{"day":"2026-11-26","kcal":700}"#,        // remplacée
                #"{"day":"2026-11-26","kcal":10}"#,         // deux fois dans le lot
                #"{"day":"2026-11-28","kcal":10000.01}"#,   // au-delà de 10 000
                #"{"day":"2026-11-28","kcal":-1}"#,         // négative
                #"{"day":"2026-12-03","kcal":5}"#,          // jour futur
                #"{"day":"2026-02-30","kcal":5}"#,          // jour impossible
                #"{"day":"2026-11-28","kcal":"beaucoup"}"#, // pas un nombre
                #"{"day":"2026-11-29","kcal":10000}"#,
                #"{"day":"2026-11-30","kcal":0}"#,
            ])
            #expect(second.received == 9 && second.imported == 2 && second.updated == 1 && second.rejected.count == 6)
            #expect(second.rejected.map(\.reference).contains("2026-02-30"))

            // Jour courant par défaut : rien encore aujourd'hui
            #expect(try await days().isEmpty)
            _ = try await importDays([#"{"day":"2026-12-02","kcal":100.456}"#])
            #expect(try await days().map(\.kcal) == [dec("100.46")])

            let range = try await days("?from=2026-11-26&to=2026-11-30")
            #expect(range.map(\.day.description) == ["2026-11-26", "2026-11-27", "2026-11-29", "2026-11-30"])
            #expect(range.map(\.kcal) == [dec("700"), dec("512.4"), dec("10000"), dec("0")])
            #expect(range.first?.importedAt == Self.now.addingTimeInterval(3600) && range[1].importedAt == Self.now)
            for bad in ["?from=2025-12-01&to=2026-12-02", "?from=2026-11-30&to=2026-11-26"] {
                #expect(try await call(app, .GET, "appios/active-energy-days\(bad)", token: t).status == .badRequest, "\(bad)")
            }

            // Taille du lot
            #expect(try await call(app, .POST, "appios/active-energy-days/import", #"{"days":[]}"#, token: t).status == .badRequest)
            let tooMany = (0..<401).map { _ in #"{"day":"2026-11-01","kcal":1}"# }
            let big = try await call(app, .POST, "appios/active-energy-days/import", #"{"days":[\#(tooMany.joined(separator: ","))]}"#, token: t)
            #expect(big.status == .badRequest && reason(big) == WeighInsError.invalidEnergyImportSize.reason)

            // Un autre compte ne voit rien
            let other = try await makeUser(app, email: "autre-energie@example.com")
            let ot = try token(app, for: other)
            try await grantConsent(app, token: ot)
            let otherDays = try await call(app, .GET, "appios/active-energy-days?from=2026-11-01&to=2026-12-02", token: ot)
            #expect(try otherDays.content.decode([DailyActiveEnergyResponseDTO].self).isEmpty)
        }
    }

    // MARK: - Concurrence avec le retrait du consentement (RG11)

    @Test("Sonde de concurrence : un retrait pendant une pesée ne laisse ni pesée ni version calculée")
    func withdrawalDuringWeighIn() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "course@example.com")
            let userID = try user.requireID()
            let t = try token(app, for: user)
            // Mode simulé : en mode serveur, chaque appel démarrerait son propre serveur
            let tester = try app.testing()
            @Sendable func send(_ method: HTTPMethod, _ path: String, _ body: String?) async throws -> HTTPStatus {
                var status: HTTPStatus = .internalServerError
                try await tester.test(method, path, beforeRequest: { req in
                    req.headers.bearerAuthorization = .init(token: t)
                    if let body {
                        req.headers.contentType = .json
                        req.body = ByteBuffer(string: body)
                    }
                }, afterResponse: { status = $0.status })
                return status
            }
            var outcomes: [HTTPStatus] = []
            for round in 0..<6 {
                try await grantConsent(app, token: t)
                #expect(try await call(app, .PATCH, "appios/health-profile", Self.zakProfile, token: t).status == .ok)
                #expect(try await weighIn(app, token: t, "2026-11-30", "86.40").status == .created)
                #expect(try await putGoal(app, token: t, Self.computedBody).status == .ok)
                // Dès le 2e tour, même cible que celle du retrait : le changement de mode met quand même à jour
                // la version du jour (amendement C4)
                #expect(try await count(app, "SELECT COUNT(*) AS n FROM calorie_goal WHERE id_user = \(bind: userID) AND mode = 'computed'") == 1)
                #expect(try await count(app, "SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g USING (id_calorie_goal) WHERE g.id_user = \(bind: userID) AND h.mode = 'computed'") == 1, "tour \(round)")

                // Pesée qui change la cible, envoyée en même temps que le retrait
                let body = #"{"weighedOn":"2026-12-02","weightKg":\#(80 + round)}"#
                async let weigh = send(.POST, "appios/weigh-ins", body)
                async let withdraw = send(.PATCH, "appios/health-consents/withdraw", nil)
                let (weighStatus, withdrawStatus) = try await (weigh, withdraw)
                #expect(withdrawStatus == .ok, "tour \(round)")
                #expect([.created, .conflict].contains(weighStatus), "tour \(round) : \(weighStatus)")
                outcomes.append(weighStatus)

                #expect(try await count(app, "SELECT COUNT(*) AS n FROM weigh_in WHERE id_user = \(bind: userID)") == 0, "tour \(round)")
                #expect(try await count(app, "SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g USING (id_calorie_goal) WHERE g.id_user = \(bind: userID) AND h.mode = 'computed'") == 0, "tour \(round)")
                #expect(try await count(app, "SELECT COUNT(*) AS n FROM calorie_goal WHERE id_user = \(bind: userID) AND mode = 'manual'") == 1, "tour \(round)")
                // Le même jour, le retrait remplace la version du jour par une version saisie
                #expect(try await count(app, "SELECT COUNT(*) AS n FROM calorie_target_history h JOIN calorie_goal g USING (id_calorie_goal) WHERE g.id_user = \(bind: userID)") == 1, "tour \(round)")
            }
            // Trace de l'ordre effectif, pour la relecture
            print("Sonde retrait/pesée :", outcomes.map(\.code))
        }
    }
}
