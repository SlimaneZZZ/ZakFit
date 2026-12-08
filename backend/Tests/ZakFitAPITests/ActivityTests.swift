import Fluent
import Foundation
import NIOCore
import SQLKit
import Testing
import Vapor
import VaporTesting
@testable import ZakFitAPI

// Tests du lot « activités » (contrat memoire-claude/a-faire/contrat-nutrition-activites-2026-12-03.md) :
// référentiels, séances, estimation par MET et import de Santé. Ils font partie de la suite « Socle avec base de test ».
extension ZakFitAPITests {
    /// Types, catégories et groupes musculaires du référentiel (02-referentiels.sql)
    enum ActivityRef {
        /// Course modérée (~10 km/h), 12050, 9,3 MET, cardio
        static let run = UUID(uuidString: "6e837b79-6e8c-561b-b010-d6c0967218d1")!
        /// Marche rapide, 17200, 4,8 MET, marche
        static let briskWalk = UUID(uuidString: "893c01da-fca5-5b1d-a946-2c33283443ba")!
        /// Yoga, 02175, 2,3 MET, yoga et souplesse
        static let yoga = UUID(uuidString: "0442d832-a4fc-5152-ad00-f8d3e6ae6e6f")!
        /// HIIT, 02214, 11 MET, cardio
        static let hiit = UUID(uuidString: "0bfb8281-7de3-5cd0-9e96-2fd91a9b9ae4")!
        /// Vélo loisir (< 16 km/h), 01010, 4 MET, cardio ; jambes et fessiers
        static let leisureCycling = UUID(uuidString: "0251c709-4f0f-5bfb-9459-83ba23d242e1")!
        /// Corde à sauter, 15551, 11,8 MET, cardio
        static let jumpRope = UUID(uuidString: "58adcde2-b682-52d6-899f-b4c00c607afa")!
        static let cardio = UUID(uuidString: "7317bfcb-58f7-5ef7-b745-501168b0fe66")!
        static let walking = UUID(uuidString: "1f6cee16-4920-5f23-951c-4c7c63e3baab")!
        static let yogaCategory = UUID(uuidString: "8ca87b6c-2190-5cff-89ff-dc48b529cbb4")!
        static let legs = UUID(uuidString: "0d59c099-4ec4-5687-8b67-52519c0cc1e8")!
        static let glutes = UUID(uuidString: "0eb3cce5-c2fb-5038-9ede-4a9c63a7f926")!
    }

    func grantConsent(_ app: Application, token t: String) async throws {
        #expect(try await call(app, .POST, "appios/health-consents", #"{"textVersion":"2026-11-v1","accepted":true}"#, token: t).status == .created)
    }

    /// Pesée insérée en SQL (la route des pesées arrive le 04/12). Sans poids : pesée importée puis ignorée.
    func addWeighIn(_ app: Application, user: User, day: String, kg: String?) async throws {
        let weight = kg.map { dec($0) }
        let source = kg == nil ? "health" : "manual"
        let healthUUID: UUID? = kg == nil ? UUID() : nil
        try await (app.db as! any SQLDatabase).raw("""
            INSERT INTO weigh_in (id_weigh_in, weighed_on, weight_kg, source, health_uuid, is_ignored, created_at, id_user)
            VALUES (\(bind: UUID()), \(bind: LocalDate(day)!), \(bind: weight), \(bind: source), \(bind: healthUUID),
                    \(bind: kg == nil), \(bind: Self.now), \(bind: try user.requireID()))
            """).run()
    }

    func setArchived(_ app: Application, _ typeID: UUID, _ archived: Bool) async throws {
        try await (app.db as! any SQLDatabase).raw("""
            UPDATE activity_type SET is_archived = \(bind: archived) WHERE id_activity_type = \(bind: typeID)
            """).run()
    }

    func activityBody(_ typeID: UUID, at instant: String, minutes: Int, kcal: String = "null", extra: String = "") -> String {
        #"{"activityTypeID":"\#(typeID)","performedAt":"\#(instant)","durationMin":\#(minutes),"kcal":\#(kcal)\#(extra)}"#
    }

    func createActivity(_ app: Application, token t: String, _ body: String) async throws -> ActivityResponseDTO {
        let res = try await call(app, .POST, "appios/activities", body, token: t)
        #expect(res.status == .created, "\(body) \(res.body.string)")
        return try res.content.decode(ActivityResponseDTO.self)
    }

    // MARK: - Référentiels (RG29)

    @Test("Référentiels d'activité : 24 types, catégories avec leurs types non archivés, groupes musculaires, filtre et langue")
    func activityReferenceData() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "ref@example.com"))

            let muscles = try await call(app, .GET, "appios/muscle-groups", token: t).content.decode([MuscleGroupResponseDTO].self)
            #expect(muscles.map(\.code) == ["core", "arms", "full_body", "back", "shoulders", "glutes", "legs", "chest"])
            #expect(muscles.first?.nameFr == "Abdominaux et gainage" && muscles.first?.nameEn == "Core")

            let typesRes = try await call(app, .GET, "appios/activity-types", token: t)
            #expect(typesRes.status == .ok)
            let types = try typesRes.content.decode([ActivityTypeResponseDTO].self)
            #expect(types.count == 24)
            // Tri par catégorie puis par nom (français par défaut) : Cardio d'abord, « Corde à sauter » en tête
            #expect(types.first?.nameFr == "Corde à sauter")
            #expect(types.map(\.activityCategory.nameFr) == types.map(\.activityCategory.nameFr).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
            let run = try #require(types.first { $0.id == ActivityRef.run })
            #expect(run.compendiumCode == "12050" && run.met == dec("9.3") && run.difficulty == .hard && !run.isArchived)
            #expect(run.nameFr == "Course modérée (~10 km/h)" && run.nameEn == "Moderate run (~10 km/h)")
            #expect(run.activityCategoryID == ActivityRef.cardio && run.activityCategory.code == "cardio")
            let cycling = try #require(types.first { $0.id == ActivityRef.leisureCycling })
            #expect(cycling.met == dec("4") && cycling.difficulty == .moderate)
            #expect(cycling.muscleGroups.map(\.id) == [ActivityRef.glutes, ActivityRef.legs])
            // Instructions vides : présentes dans le JSON, à null
            #expect(typesRes.body.string.contains(#""instructionsFr":null"#) && typesRes.body.string.contains(#""instructionsEn":null"#))

            // Anglais : catégories et types triés sur le nom anglais
            let english = try await call(app, .GET, "appios/activity-types?lang=en", token: t).content.decode([ActivityTypeResponseDTO].self)
            #expect(english.first?.nameEn == "Easy run (~8 km/h)")
            #expect(english.map(\.activityCategory.code).reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
                    == ["cardio", "sports", "strength", "walking", "yoga"])

            // Filtre par catégorie
            let walking = try await call(app, .GET, "appios/activity-types?activityCategoryID=\(ActivityRef.walking)", token: t).content.decode([ActivityTypeResponseDTO].self)
            #expect(walking.map(\.nameFr) == ["Marche lente", "Marche modérée", "Marche rapide", "Randonnée"])
            #expect(try await call(app, .GET, "appios/activity-types?activityCategoryID=\(UUID())", token: t).content.decode([ActivityTypeResponseDTO].self).isEmpty)
            for bad in ["activityCategoryID=abc", "lang=de"] {
                #expect(try await call(app, .GET, "appios/activity-types?\(bad)", token: t).status == .badRequest, "\(bad)")
            }

            // Catégories triées par nom, avec leurs types
            let categories = try await call(app, .GET, "appios/activity-categories", token: t).content.decode([ActivityCategoryWithTypesDTO].self)
            #expect(categories.map(\.code) == ["cardio", "walking", "strength", "sports", "yoga"])
            #expect(categories.map(\.activityTypes.count) == [10, 4, 3, 5, 2])
            let yogaCategory = try #require(categories.first { $0.id == ActivityRef.yogaCategory })
            #expect(yogaCategory.nameFr == "Yoga et souplesse" && yogaCategory.activityTypes.map(\.nameFr) == ["Pilates", "Yoga"])

            // Un type archivé disparaît des deux listes
            try await setArchived(app, ActivityRef.yoga, true)
            let afterArchive = try await call(app, .GET, "appios/activity-categories", token: t).content.decode([ActivityCategoryWithTypesDTO].self)
            #expect(afterArchive.first { $0.id == ActivityRef.yogaCategory }?.activityTypes.map(\.nameFr) == ["Pilates"])
            #expect(try await call(app, .GET, "appios/activity-types", token: t).content.decode([ActivityTypeResponseDTO].self).count == 23)
            try await setArchived(app, ActivityRef.yoga, false)
        }
    }

    // MARK: - Création et estimation (RG29 à RG31, RG38)

    @Test("Séance : oracle 290,50, unknown sans consentement puis sans pesée, âge, contrôles RG29 et RG30, jour local")
    func activityCreateAndEstimate() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "estimate@example.com")
            let t = try token(app, for: user)
            func estimate(_ typeID: UUID, _ minutes: Int) async throws -> TestingHTTPResponse {
                try await call(app, .POST, "appios/activities/estimate", #"{"activityTypeID":"\#(typeID)","durationMin":\#(minutes)}"#, token: t)
            }

            // Sans consentement : ni estimation, ni poids
            let noConsentRes = try await estimate(ActivityRef.run, 30)
            #expect(noConsentRes.status == .ok)
            let noConsent = try noConsentRes.content.decode(ActivityEstimateResponseDTO.self)
            #expect(noConsent.kcal == nil && noConsent.kcalStatus == .unknown && noConsent.met == dec("9.3"))
            #expect(noConsent.weightKg == nil && noConsent.durationMin == 30 && noConsent.unavailableReason == .noConsent)
            #expect(!noConsent.outsideFormulaAgeRange)
            #expect(noConsentRes.body.string.contains(#""kcal":null"#) && noConsentRes.body.string.contains(#""weightKg":null"#))
            let unknownRes = try await call(app, .POST, "appios/activities", activityBody(ActivityRef.run, at: "2026-12-01T06:30:00Z", minutes: 30), token: t)
            #expect(unknownRes.status == .created)
            let unknown = try unknownRes.content.decode(ActivityResponseDTO.self)
            #expect(unknown.kcal == nil && unknown.kcalStatus == .unknown && unknown.source == .manual && unknown.healthUUID == nil)
            #expect(unknown.performedOn == LocalDate("2026-12-01") && unknown.durationMin == 30)
            #expect(unknown.activityTypeNameFr == "Course modérée (~10 km/h)" && unknown.activityCategoryCode == "cardio")
            #expect(unknown.createdAt == Self.now && unknown.updatedAt == Self.now)
            #expect(unknownRes.body.string.contains(#""kcal":null"#) && unknownRes.body.string.contains(#""healthUUID":null"#))

            // Consentement sans pesée
            try await grantConsent(app, token: t)
            let noWeight = try await estimate(ActivityRef.run, 30).content.decode(ActivityEstimateResponseDTO.self)
            #expect(noWeight.kcal == nil && noWeight.kcalStatus == .unknown && noWeight.unavailableReason == .noWeight)

            // Dernière pesée non ignorée, par jour décroissant : 70 kg le 30/11 (celle du 01/12 est ignorée)
            try await addWeighIn(app, user: user, day: "2026-11-01", kg: "80")
            try await addWeighIn(app, user: user, day: "2026-11-30", kg: "70")
            try await addWeighIn(app, user: user, day: "2026-12-01", kg: nil)
            let oracle = try await estimate(ActivityRef.run, 30).content.decode(ActivityEstimateResponseDTO.self)
            #expect(oracle.kcal == dec("290.5") && oracle.kcalStatus == .estimated && oracle.weightKg == dec("70"))
            #expect(oracle.unavailableReason == nil && !oracle.outsideFormulaAgeRange)

            // RG12 : âge hors de 19 à 59 ans d'après l'année de naissance du profil (2026 − année)
            for (year, outside) in [(1990, false), (1967, false), (1966, true), (2008, true), (2007, false)] {
                #expect(try await call(app, .PATCH, "appios/health-profile", #"{"birthYear":\#(year)}"#, token: t).status == .ok)
                #expect(try await estimate(ActivityRef.run, 30).content.decode(ActivityEstimateResponseDTO.self).outsideFormulaAgeRange == outside, "\(year)")
            }

            // Enregistrement : estimées (290,50), saisies (arrondies à 2 décimales)
            let estimated = try await createActivity(app, token: t, activityBody(ActivityRef.run, at: "2026-12-01T06:30:00Z", minutes: 30))
            #expect(estimated.kcal == dec("290.5") && estimated.kcalStatus == .estimated)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity WHERE id_activity = \(bind: estimated.id) AND kcal = 290.50 AND kcal_status = 'estimated'") == 1)
            let entered = try await createActivity(app, token: t, activityBody(ActivityRef.yoga, at: "2026-12-01T18:00:00Z", minutes: 45, kcal: "250.555"))
            #expect(entered.kcal == dec("250.56") && entered.kcalStatus == .entered)
            let zero = try await createActivity(app, token: t, activityBody(ActivityRef.yoga, at: "2026-12-01T18:00:00Z", minutes: 45, kcal: "0"))
            #expect(zero.kcal == 0 && zero.kcalStatus == .entered)

            // RG38 : 23 h 30 UTC le 01/12 est déjà le 02/12 à Paris ; 22 h 59 UTC est encore le 01/12. Début = maintenant accepté.
            let lateEvening = try await createActivity(app, token: t, activityBody(ActivityRef.hiit, at: "2026-12-01T23:30:00Z", minutes: 20, kcal: "200"))
            #expect(lateEvening.performedOn == LocalDate("2026-12-02"))
            #expect(try await createActivity(app, token: t, activityBody(ActivityRef.hiit, at: "2026-12-01T22:59:59Z", minutes: 20, kcal: "200")).performedOn == LocalDate("2026-12-01"))
            #expect(try await createActivity(app, token: t, activityBody(ActivityRef.hiit, at: "2026-12-02T10:00:00Z", minutes: 20, kcal: "200")).performedOn == LocalDate("2026-12-02"))
            // performedOn envoyé par le client : ignoré
            #expect(try await createActivity(app, token: t, activityBody(ActivityRef.hiit, at: "2026-12-01T23:30:00Z", minutes: 20, kcal: "200", extra: #","performedOn":"2026-01-01""#)).performedOn == LocalDate("2026-12-02"))

            // healthUUID d'un objet écrit dans Santé : source manual ; un second usage répond 409
            let written = UUID()
            let withHealth = try await createActivity(app, token: t, activityBody(ActivityRef.run, at: "2026-12-01T07:00:00Z", minutes: 30, extra: #","healthUUID":"\#(written)""#))
            #expect(withHealth.source == .manual && withHealth.healthUUID == written)
            let taken = try await call(app, .POST, "appios/activities", activityBody(ActivityRef.run, at: "2026-12-01T08:00:00Z", minutes: 30, extra: #","healthUUID":"\#(written)""#), token: t)
            #expect(taken.status == .conflict && reason(taken) == "Cet identifiant Santé est déjà enregistré sur une autre séance.")

            // RG29 : type inconnu 404, type archivé 409 (l'estimation reste possible)
            let unknownType = try await call(app, .POST, "appios/activities", activityBody(UUID(), at: "2026-12-01T06:30:00Z", minutes: 30), token: t)
            #expect(unknownType.status == .notFound && reason(unknownType) == "Type d'activité introuvable.")
            #expect(try await estimate(UUID(), 30).status == .notFound)
            try await setArchived(app, ActivityRef.yoga, true)
            let archived = try await call(app, .POST, "appios/activities", activityBody(ActivityRef.yoga, at: "2026-12-01T06:30:00Z", minutes: 30), token: t)
            #expect(archived.status == .conflict && reason(archived) == "Ce type d'activité est archivé : choisis-en un autre.")
            #expect(try await estimate(ActivityRef.yoga, 60).content.decode(ActivityEstimateResponseDTO.self).kcal == dec("91"))
            try await setArchived(app, ActivityRef.yoga, false)

            // RG30 et RG31 : durée de 1 à 600, début pas dans le futur, kcal de 0 à 5 000
            let rejections: [(String, String)] = [
                (activityBody(ActivityRef.run, at: "2026-12-01T06:30:00Z", minutes: 0), "La durée doit être un nombre entier de 1 à 600 minutes."),
                (activityBody(ActivityRef.run, at: "2026-12-01T06:30:00Z", minutes: 601), "La durée doit être un nombre entier de 1 à 600 minutes."),
                (activityBody(ActivityRef.run, at: "2026-12-02T10:00:01Z", minutes: 30), "Le début d'une séance ne peut pas être dans le futur."),
                (activityBody(ActivityRef.run, at: "2026-12-01T06:30:00Z", minutes: 30, kcal: "5000.01"), "Les calories doivent être comprises entre 0 et 5 000."),
                (activityBody(ActivityRef.run, at: "2026-12-01T06:30:00Z", minutes: 30, kcal: "-1"), "Les calories doivent être comprises entre 0 et 5 000."),
            ]
            for (body, message) in rejections {
                let res = try await call(app, .POST, "appios/activities", body, token: t)
                #expect(res.status == .badRequest && reason(res) == message, "\(body)")
            }
            #expect(try await call(app, .POST, "appios/activities", #"{"activityTypeID":"\#(ActivityRef.run)","durationMin":30}"#, token: t).status == .badRequest)
            #expect(try await estimate(ActivityRef.run, 0).status == .badRequest)
            #expect(try await estimate(ActivityRef.run, 601).status == .badRequest)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity") == 9)

            // Une estimation au-delà de 5 000 kcal est bornée au maximum de RG31 : 300 kg, corde à sauter, 600 min
            try await addWeighIn(app, user: user, day: "2026-12-02", kg: "300")
            #expect(try await estimate(ActivityRef.jumpRope, 600).content.decode(ActivityEstimateResponseDTO.self).kcal == 5000)
            let capped = try await createActivity(app, token: t, activityBody(ActivityRef.jumpRope, at: "2026-12-01T06:30:00Z", minutes: 600))
            #expect(capped.kcal == 5000 && capped.kcalStatus == .estimated)
        }
    }

    // MARK: - Liste (RG31, RG32, RG38)

    @Test("Liste des séances : filtres type, catégorie, durée minimale et plage ; quatre tris ; pagination")
    func activityListFiltersAndSorts() async throws {
        try await withAuthApp { app in
            let t = try token(app, for: try await makeUser(app, email: "list@example.com"))
            // A à E : la séance D (23 h 30 UTC le 01/12) tombe le 02/12 à Paris
            let a = try await createActivity(app, token: t, activityBody(ActivityRef.run, at: "2026-11-28T07:00:00Z", minutes: 30, kcal: "290"))
            let b = try await createActivity(app, token: t, activityBody(ActivityRef.yoga, at: "2026-11-29T18:00:00Z", minutes: 60, kcal: "80"))
            let c = try await createActivity(app, token: t, activityBody(ActivityRef.briskWalk, at: "2026-11-30T12:00:00Z", minutes: 45))
            let d = try await createActivity(app, token: t, activityBody(ActivityRef.hiit, at: "2026-12-01T23:30:00Z", minutes: 20, kcal: "230"))
            let e = try await createActivity(app, token: t, activityBody(ActivityRef.run, at: "2026-12-02T08:00:00Z", minutes: 90, kcal: "870"))
            // La séance d'un autre compte n'apparaît jamais
            let other = try token(app, for: try await makeUser(app, email: "list2@example.com"))
            _ = try await createActivity(app, token: other, activityBody(ActivityRef.run, at: "2026-12-01T07:00:00Z", minutes: 50, kcal: "400"))

            func list(_ query: String) async throws -> PageDTO<ActivityResponseDTO> {
                let res = try await call(app, .GET, "appios/activities\(query)", token: t)
                #expect(res.status == .ok, "\(query)")
                return try res.content.decode(PageDTO<ActivityResponseDTO>.self)
            }
            func ids(_ query: String) async throws -> [UUID] { try await list(query).items.map(\.id) }

            let all = try await list("")
            #expect(all.items.map(\.id) == [e.id, d.id, c.id, b.id, a.id])
            #expect(all.metadata.page == 1 && all.metadata.per == 10 && all.metadata.total == 5)
            #expect(all.items[1].performedOn == LocalDate("2026-12-02") && all.items[1].activityCategoryCode == "cardio")
            #expect(all.items[2].kcal == nil && all.items[2].kcalStatus == .unknown)
            #expect(all.items[3].activityCategoryID == ActivityRef.yogaCategory && all.items[3].activityTypeNameEn == "Yoga")

            // Filtres
            #expect(try await ids("?activityTypeID=\(ActivityRef.run)") == [e.id, a.id])
            #expect(try await ids("?activityCategoryID=\(ActivityRef.cardio)") == [e.id, d.id, a.id])
            #expect(try await ids("?minDuration=45") == [e.id, c.id, b.id])
            #expect(try await ids("?from=2026-11-29&to=2026-12-01") == [c.id, b.id])
            #expect(try await ids("?from=2026-12-02&to=2026-12-02") == [e.id, d.id])
            #expect(try await ids("?from=2026-12-01") == [e.id, d.id])
            #expect(try await ids("?to=2026-11-28") == [a.id])
            #expect(try await ids("?activityCategoryID=\(ActivityRef.cardio)&minDuration=30&to=2026-12-01") == [a.id])
            #expect(try await list("?activityTypeID=\(UUID())").metadata.total == 0)

            // Tris : par date, par type (nom dans la langue, puis date décroissante), par durée (puis date décroissante)
            #expect(try await ids("?sort=date_desc") == [e.id, d.id, c.id, b.id, a.id])
            #expect(try await ids("?sort=date_asc") == [a.id, b.id, c.id, d.id, e.id])
            // Course modérée (E, A), HIIT, Marche rapide, Yoga
            #expect(try await ids("?sort=type") == [e.id, a.id, d.id, c.id, b.id])
            // Brisk walk, HIIT, Moderate run (E, A), Yoga
            #expect(try await ids("?sort=type&lang=en") == [c.id, d.id, e.id, a.id, b.id])
            #expect(try await ids("?sort=duration") == [e.id, b.id, c.id, a.id, d.id])

            // Pagination : seule la page demandée, total de la liste filtrée
            let page1 = try await list("?per=2")
            #expect(page1.items.map(\.id) == [e.id, d.id] && page1.metadata.total == 5 && page1.metadata.per == 2)
            #expect(try await ids("?per=2&page=2") == [c.id, b.id])
            let page3 = try await list("?per=2&page=3&sort=duration")
            #expect(page3.items.map(\.id) == [d.id] && page3.metadata.page == 3 && page3.metadata.total == 5)
            let beyond = try await list("?per=2&page=4")
            #expect(beyond.items.isEmpty && beyond.metadata.total == 5)

            for bad in ["?sort=name", "?minDuration=0", "?minDuration=601", "?minDuration=abc", "?from=2026-12-02&to=2026-12-01",
                        "?activityTypeID=abc", "?activityCategoryID=1", "?per=101", "?page=0", "?lang=de", "?from=2026-02-30"] {
                #expect(try await call(app, .GET, "appios/activities\(bad)", token: t).status == .badRequest, "\(bad)")
            }
        }
    }

    // MARK: - Modification (RG29 à RG31, RG38)

    @Test("PATCH d'une séance : nouvelle estimation si type ou durée change, kcal: null explicite, performed_on recalculé")
    func activityUpdate() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "patch@example.com")
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            try await addWeighIn(app, user: user, day: "2026-11-30", kg: "70")
            let created = try await createActivity(app, token: t, activityBody(ActivityRef.run, at: "2026-12-01T06:30:00Z", minutes: 30))
            #expect(created.kcal == dec("290.5"))
            let path = "appios/activities/\(created.id)"
            func patch(_ body: String) async throws -> ActivityResponseDTO {
                let res = try await call(app, .PATCH, path, body, token: t)
                #expect(res.status == .ok, "\(body) \(res.body.string)")
                return try res.content.decode(ActivityResponseDTO.self)
            }

            // Kcal estimées : la durée puis le type changent, elles sont estimées de nouveau
            let longer = try await patch(#"{"durationMin":60}"#)
            #expect(longer.kcal == dec("581") && longer.kcalStatus == .estimated && longer.durationMin == 60)
            let walk = try await patch(#"{"activityTypeID":"\#(ActivityRef.briskWalk)"}"#)
            #expect(walk.kcal == dec("266") && walk.activityTypeID == ActivityRef.briskWalk && walk.activityCategoryCode == "walking")
            // Kcal saisies : elles ne bougent plus
            let typed = try await patch(#"{"kcal":300}"#)
            #expect(typed.kcal == dec("300") && typed.kcalStatus == .entered)
            #expect(try await patch(#"{"durationMin":30}"#).kcal == dec("300"))
            #expect(try await patch(#"{"activityTypeID":"\#(ActivityRef.run)"}"#).kcalStatus == .entered)
            // kcal: null explicite : nouvelle estimation, (9,3 − 1) × 70 × 0,5
            let again = try await patch(#"{"kcal":null}"#)
            #expect(again.kcal == dec("290.5") && again.kcalStatus == .estimated)
            // Les autres champs absents restent inchangés
            #expect(again.performedAt == created.performedAt && again.performedOn == created.performedOn && again.durationMin == 30)

            // performedAt : jour local recalculé dans le fuseau actuel ; le reste inchangé
            let moved = try await patch(#"{"performedAt":"2026-12-01T23:30:00Z"}"#)
            #expect(moved.performedOn == LocalDate("2026-12-02") && moved.kcal == dec("290.5") && moved.updatedAt == Self.now)
            let other = try await createActivity(app, token: t, activityBody(ActivityRef.hiit, at: "2026-12-01T23:30:00Z", minutes: 20, kcal: "200"))
            user.timeZone = "UTC"
            try await user.save(on: app.db)
            #expect(try await patch(#"{"performedAt":"2026-12-01T23:40:00Z"}"#).performedOn == LocalDate("2026-12-01"))
            // RG38 : la séance dont le début ne change pas garde son jour figé, même après le changement de fuseau
            let otherPatched = try await call(app, .PATCH, "appios/activities/\(other.id)", #"{"durationMin":25}"#, token: t).content.decode(ActivityResponseDTO.self)
            #expect(otherPatched.performedOn == LocalDate("2026-12-02") && otherPatched.durationMin == 25 && otherPatched.kcal == dec("200"))

            // healthUUID ajouté après coup, puis retiré
            let written = UUID()
            #expect(try await patch(#"{"healthUUID":"\#(written)"}"#).healthUUID == written)
            let taken = try await call(app, .PATCH, "appios/activities/\(other.id)", #"{"healthUUID":"\#(written)"}"#, token: t)
            #expect(taken.status == .conflict)
            #expect(try await patch(#"{"healthUUID":null}"#).healthUUID == nil)

            // Contrôles rejoués ; rien ne change en cas de refus
            let rejections: [(String, HTTPStatus, String)] = [
                ("{}", .badRequest, "Aucun champ à modifier."),
                (#"{"durationMin":0}"#, .badRequest, "La durée doit être un nombre entier de 1 à 600 minutes."),
                (#"{"durationMin":601}"#, .badRequest, "La durée doit être un nombre entier de 1 à 600 minutes."),
                (#"{"durationMin":null}"#, .badRequest, "Le champ durationMin ne peut pas être vide."),
                (#"{"activityTypeID":null}"#, .badRequest, "Le champ activityTypeID ne peut pas être vide."),
                (#"{"performedAt":"2026-12-02T10:00:01Z"}"#, .badRequest, "Le début d'une séance ne peut pas être dans le futur."),
                (#"{"kcal":5001}"#, .badRequest, "Les calories doivent être comprises entre 0 et 5 000."),
                (#"{"activityTypeID":"\#(UUID())"}"#, .notFound, "Type d'activité introuvable."),
            ]
            for (body, status, message) in rejections {
                let res = try await call(app, .PATCH, path, body, token: t)
                #expect(res.status == status && reason(res) == message, "\(body)")
            }
            try await setArchived(app, ActivityRef.yoga, true)
            #expect(try await call(app, .PATCH, path, #"{"activityTypeID":"\#(ActivityRef.yoga)"}"#, token: t).status == .conflict)
            try await setArchived(app, ActivityRef.yoga, false)
            let unchanged = try await call(app, .GET, path, token: t).content.decode(ActivityResponseDTO.self)
            #expect(unchanged.kcal == dec("290.5") && unchanged.durationMin == 30 && unchanged.activityTypeID == ActivityRef.run)
            #expect(try await call(app, .PATCH, "appios/activities/pas-un-uuid", #"{"durationMin":30}"#, token: t).status == .badRequest)
            #expect(try await call(app, .PATCH, "appios/activities/\(UUID())", #"{"durationMin":30}"#, token: t).status == .notFound)

            // Le type actuel, archivé depuis, reste modifiable sur ses autres champs
            try await setArchived(app, ActivityRef.run, true)
            #expect(try await patch(#"{"durationMin":40,"activityTypeID":"\#(ActivityRef.run)"}"#).kcal == dec("387.33"))
            try await setArchived(app, ActivityRef.run, false)

            // Sans pesée, kcal: null passe à « non renseignées »
            try await (app.db as! any SQLDatabase).raw("DELETE FROM weigh_in").run()
            let cleared = try await patch(#"{"kcal":null}"#)
            #expect(cleared.kcal == nil && cleared.kcalStatus == .unknown)
        }
    }

    // MARK: - Données d'un autre utilisateur (RG09)

    @Test("RG09 : la séance d'un autre répond 404 en lecture, modification et suppression, et reste intacte")
    func activityOtherUsersData() async throws {
        try await withAuthApp { app in
            let owner = try token(app, for: try await makeUser(app, email: "owner-a@example.com"))
            let intruder = try token(app, for: try await makeUser(app, email: "intruder-a@example.com"))
            let activity = try await createActivity(app, token: owner, activityBody(ActivityRef.run, at: "2026-12-01T06:30:00Z", minutes: 30, kcal: "321"))
            let path = "appios/activities/\(activity.id)"
            for (method, body) in [(HTTPMethod.GET, nil), (.PATCH, #"{"durationMin":10}"#), (.PATCH, #"{"kcal":null}"#), (.DELETE, nil)] as [(HTTPMethod, String?)] {
                let res = try await call(app, method, path, body, token: intruder)
                #expect(res.status == .notFound && reason(res) == "Séance introuvable.", "\(method)")
                #expect(!res.body.string.contains("321"))
            }
            #expect(try await call(app, .GET, "appios/activities", token: intruder).content.decode(PageDTO<ActivityResponseDTO>.self).metadata.total == 0)
            let after = try await call(app, .GET, path, token: owner).content.decode(ActivityResponseDTO.self)
            #expect(after.durationMin == 30 && after.kcal == dec("321") && after.kcalStatus == .entered)

            // Les identifiants de Santé d'un autre compte ne comptent pas : ni doublon, ni source ZakFit, ni 409
            let ownerUser = try #require(try await User.query(on: app.db).filter(\.$email == "owner-a@example.com").first())
            let intruderUser = try #require(try await User.query(on: app.db).filter(\.$email == "intruder-a@example.com").first())
            try await grantConsent(app, token: owner)
            try await grantConsent(app, token: intruder)
            let written = "5b5b5b5b-0000-4000-8000-000000000001"
            let imported = "5b5b5b5b-0000-4000-8000-000000000002"
            let forPost = "5b5b5b5b-0000-4000-8000-000000000003"
            let forPatch = "5b5b5b5b-0000-4000-8000-000000000004"
            for uuid in [written, forPost, forPatch] {
                _ = try await createActivity(app, token: owner, activityBody(ActivityRef.run, at: "2026-11-30T06:30:00Z", minutes: 20, kcal: "200", extra: #","healthUUID":"\#(uuid)""#))
            }
            func workout(_ uuid: String) -> String {
                #"{"healthUUID":"\#(uuid)","healthWorkoutType":"running","performedAt":"2026-11-29T07:00:00Z","durationMin":25,"kcal":250}"#
            }
            let ownerImport = try await call(app, .POST, "appios/activities/import", #"{"workouts":[\#(workout(imported))]}"#, token: owner)
            #expect(try ownerImport.content.decode(ActivityImportResultDTO.self).imported == 1)
            let intruderImport = try await call(app, .POST, "appios/activities/import", #"{"workouts":[\#(workout(written)),\#(workout(imported))]}"#, token: intruder)
                .content.decode(ActivityImportResultDTO.self)
            #expect(intruderImport.imported == 2 && intruderImport.skippedOwnSource == 0 && intruderImport.skippedDuplicates == 0)
            let posted = try await call(app, .POST, "appios/activities", activityBody(ActivityRef.run, at: "2026-11-30T06:30:00Z", minutes: 20, kcal: "200", extra: #","healthUUID":"\#(forPost)""#), token: intruder)
            #expect(posted.status == .created)
            let plain = try await createActivity(app, token: intruder, activityBody(ActivityRef.run, at: "2026-11-30T08:00:00Z", minutes: 15, kcal: "150"))
            let patched = try await call(app, .PATCH, "appios/activities/\(plain.id)", #"{"healthUUID":"\#(forPatch)"}"#, token: intruder)
            #expect(patched.status == .ok)
            // Chaque compte garde ses propres séances : 3 saisies et 1 importée chez le propriétaire, 2 importées, 1 créée et 1 modifiée chez l'intrus
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: ownerUser.requireID()) AND health_uuid IS NOT NULL") == 4)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: intruderUser.requireID()) AND health_uuid IS NOT NULL") == 4)

            // Le propriétaire supprime sa séance saisie : la ligne disparaît
            #expect(try await call(app, .DELETE, path, token: owner).status == .noContent)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity WHERE id_activity = \(bind: activity.id)") == 0)
            #expect(try await call(app, .GET, path, token: owner).status == .notFound)
        }
    }

    // MARK: - Import de Santé (RG30, RG31, RG33)

    @Test("Import de Santé : ordre des contrôles, doublons du lot, rejets sans échec du lot, second envoi sans effet, séance ignorée")
    func activityImport() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "import@example.com")
            let t = try token(app, for: user)
            func importBatch(_ workouts: [String], token: String? = nil) async throws -> TestingHTTPResponse {
                try await call(app, .POST, "appios/activities/import", #"{"workouts":[\#(workouts.joined(separator: ","))]}"#, token: token ?? t)
            }
            func result(_ workouts: [String]) async throws -> ActivityImportResultDTO {
                let res = try await importBatch(workouts)
                #expect(res.status == .ok, "\(res.body.string)")
                return try res.content.decode(ActivityImportResultDTO.self)
            }
            func workout(_ uuid: String, _ type: String, _ at: String, _ minutes: Int, kcal: String? = nil) -> String {
                #"{"healthUUID":"\#(uuid)","healthWorkoutType":"\#(type)","performedAt":"\#(at)","durationMin":\#(minutes)\#(kcal.map { #","kcal":\#($0)"# } ?? "")}"#
            }

            // Sans consentement : 409
            let refused = try await importBatch([workout(UUID().uuidString, "running", "2026-11-25T17:10:00Z", 42)])
            #expect(refused.status == .conflict && reason(refused) == "Cette action demande un consentement santé actif.")
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity") == 0)

            try await grantConsent(app, token: t)
            try await addWeighIn(app, user: user, day: "2026-11-30", kg: "70")
            // Séance écrite par ZakFit dans Santé, avec son identifiant
            let own = "7a7a7a7a-0000-4000-8000-000000000007"
            let manual = try await createActivity(app, token: t, activityBody(ActivityRef.run, at: "2026-11-24T07:00:00Z", minutes: 30, kcal: "300", extra: #","healthUUID":"\#(own)""#))

            let w1 = "0f9e8d7c-6b5a-4493-8271-605f4e3d2c1b"
            let w3 = "3a3a3a3a-0000-4000-8000-000000000003"
            let w4 = "4a4a4a4a-0000-4000-8000-000000000004"
            let w5 = "5a5a5a5a-0000-4000-8000-000000000005"
            let w9 = "9a9a9a9a-0000-4000-8000-000000000009"
            let batch = [
                workout(w1, "running", "2026-11-25T17:10:00Z", 42, kcal: "401.2"),                  // importée, kcal saisies
                workout("1e2d3c4b-5a69-4788-9766-5544332211aa", "golf", "2026-11-26T09:00:00Z", 120), // sans équivalent
                workout(w3, "yoga", "2026-11-26T18:00:00Z", 700),                                    // 700 minutes : refusée
                workout(w4, "cycling", "2026-11-26T23:30:00Z", 60),                                  // importée, kcal estimées
                workout(w5, "running", "2026-12-02T10:30:00Z", 30),                                  // future : refusée
                workout(w1, "running", "2026-11-25T17:10:00Z", 42, kcal: "401.2"),                  // doublon dans le lot
                workout(own, "running", "2026-11-24T07:00:00Z", 30, kcal: "300"),                    // écrite par ZakFit
                #"{"healthWorkoutType":"running","performedAt":"2026-11-20T10:00:00Z","durationMin":30}"#, // sans identifiant
                workout(w9, "tennis", "2026-11-27T10:00:00Z", 60, kcal: "6000"),                    // kcal hors bornes
            ]
            let first = try await result(batch)
            #expect(first.received == 9 && first.imported == 2 && first.skippedDuplicates == 1 && first.skippedIgnored == 0)
            #expect(first.skippedOwnSource == 1 && first.skippedUnmapped == 1)
            #expect(first.rejected == [
                ImportRejectionDTO(reference: w3, reason: "La durée doit être un nombre entier de 1 à 600 minutes."),
                ImportRejectionDTO(reference: w5, reason: "Le début d'une séance ne peut pas être dans le futur."),
                ImportRejectionDTO(reference: "2026-11-20", reason: "L'identifiant Santé (healthUUID) est absent ou n'est pas un UUID."),
                ImportRejectionDTO(reference: w9, reason: "Les calories doivent être comprises entre 0 et 5 000."),
            ])

            // Séances importées : source health, jour local à Paris, kcal saisies ou estimées ((4 − 1) × 70 × 1)
            let listed = try await call(app, .GET, "appios/activities?sort=date_asc", token: t).content.decode(PageDTO<ActivityResponseDTO>.self)
            #expect(listed.metadata.total == 3)
            let running = try #require(listed.items.first { $0.healthUUID == UUID(uuidString: w1) })
            #expect(running.source == .health && running.kcal == dec("401.2") && running.kcalStatus == .entered)
            #expect(running.activityTypeID == ActivityRef.run && running.durationMin == 42 && running.performedOn == LocalDate("2026-11-25"))
            let cycling = try #require(listed.items.first { $0.healthUUID == UUID(uuidString: w4) })
            #expect(cycling.source == .health && cycling.kcal == dec("210") && cycling.kcalStatus == .estimated)
            #expect(cycling.activityTypeID == ActivityRef.leisureCycling && cycling.performedOn == LocalDate("2026-11-27"))

            // Le même lot envoyé deux fois : rien de plus
            let second = try await result(batch)
            #expect(second.received == 9 && second.imported == 0 && second.skippedDuplicates == 3 && second.skippedOwnSource == 1)
            #expect(second.skippedUnmapped == 1 && second.skippedIgnored == 0 && second.rejected.count == 4)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity") == 3)

            // Supprimer une séance importée la marque ignorée, kcal effacées ; elle disparaît et ne revient pas
            let path = "appios/activities/\(running.id)"
            #expect(try await call(app, .DELETE, path, token: t).status == .noContent)
            #expect(try await count(app, """
                SELECT COUNT(*) AS n FROM activity WHERE id_activity = \(bind: running.id)
                AND is_ignored = TRUE AND kcal IS NULL AND kcal_status = 'unknown' AND source = 'health' AND duration_min = 42
                """) == 1)
            for (method, body) in [(HTTPMethod.GET, nil), (.PATCH, #"{"durationMin":10}"#), (.DELETE, nil)] as [(HTTPMethod, String?)] {
                #expect(try await call(app, method, path, body, token: t).status == .notFound, "\(method)")
            }
            #expect(try await call(app, .GET, "appios/activities", token: t).content.decode(PageDTO<ActivityResponseDTO>.self).items.map(\.id).contains(running.id) == false)
            let afterIgnore = try await result([workout(w1, "running", "2026-11-25T17:10:00Z", 42, kcal: "401.2")])
            #expect(afterIgnore.received == 1 && afterIgnore.imported == 0 && afterIgnore.skippedIgnored == 1)
            // L'identifiant d'une séance ignorée ne peut pas non plus revenir par la saisie
            #expect(try await call(app, .POST, "appios/activities", activityBody(ActivityRef.run, at: "2026-11-25T17:10:00Z", minutes: 42, extra: #","healthUUID":"\#(w1)""#), token: t).status == .conflict)

            // Une séance importée garde son identifiant Santé
            #expect(try await call(app, .PATCH, "appios/activities/\(cycling.id)", #"{"healthUUID":null}"#, token: t).status == .badRequest)
            #expect(try await call(app, .PATCH, "appios/activities/\(cycling.id)", #"{"kcal":null,"durationMin":30}"#, token: t)
                .content.decode(ActivityResponseDTO.self).kcal == dec("105"))
            // La séance saisie, elle, est vraiment supprimée
            #expect(try await call(app, .DELETE, "appios/activities/\(manual.id)", token: t).status == .noContent)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity WHERE id_activity = \(bind: manual.id)") == 0)

            // Taille du lot : 1 à 500 ; 500 séances sans équivalent passent
            #expect(try await importBatch([]).status == .badRequest)
            let tooMany = try await importBatch(Array(repeating: workout(UUID().uuidString, "golf", "2026-11-26T09:00:00Z", 10), count: 501))
            #expect(tooMany.status == .badRequest && reason(tooMany) == "Un import compte de 1 à 500 séances.")
            let full = try await result((0..<500).map { _ in workout(UUID().uuidString, "golf", "2026-11-26T09:00:00Z", 10) })
            #expect(full.received == 500 && full.skippedUnmapped == 500 && full.imported == 0)
        }
    }

    @Test("Lots de 500 séances et de 500 pesées acceptés par un vrai serveur, sans 413 (relecture lot C, C1)")
    func healthImportFullBatchBodySize() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "import-batch@example.com")
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            // Golf n'a pas d'équivalent : chaque séance est écartée sans écrire en base, le lot reste valide.
            let workouts = (0..<500).map { i in
                #"{"healthUUID":"\#(UUID())","healthWorkoutType":"golf","performedAt":"2026-11-25T07:00:00Z","durationMin":\#(30 + i % 60),"kcal":250.5}"#
            }
            let workoutBody = #"{"workouts":[\#(workouts.joined(separator: ","))]}"#
            let weighIns = (0..<500).map { i in
                let day = LocalDate("2026-11-30")!.adding(days: -i)
                return #"{"healthUUID":"\#(UUID())","weighedOn":"\#(day)","weightKg":72.4}"#
            }
            let weighInBody = #"{"weighIns":[\#(weighIns.joined(separator: ","))]}"#
            // La limite par défaut de Vapor (16 Ko) aurait refusé ces deux corps.
            #expect(workoutBody.utf8.count > 16_384 && weighInBody.utf8.count > 16_384)

            let tester = try app.testing(method: .running(port: 0))
            func post(_ path: String, _ body: String) async throws -> (HTTPStatus, String) {
                var outcome: (HTTPStatus, String) = (.internalServerError, "")
                try await tester.test(.POST, path, beforeRequest: { req in
                    req.headers.contentType = .json
                    req.body = ByteBuffer(string: body)
                    req.headers.bearerAuthorization = .init(token: t)
                }, afterResponse: { res in
                    outcome = (res.status, res.body.string)
                })
                return outcome
            }
            let (workoutStatus, workoutResponse) = try await post("appios/activities/import", workoutBody)
            #expect(workoutStatus == .ok, "\(workoutResponse)")
            #expect(workoutResponse.contains(#""received":500"#) && workoutResponse.contains(#""skippedUnmapped":500"#), "\(workoutResponse)")

            let (weighInStatus, weighInResponse) = try await post("appios/weigh-ins/import", weighInBody)
            #expect(weighInStatus == .ok, "\(weighInResponse)")
            #expect(weighInResponse.contains(#""received":500"#), "\(weighInResponse)")
        }
    }

    @Test("Deux imports simultanés du même lot : chaque séance n'est importée qu'une fois, sans erreur 500")
    func activityConcurrentImports() async throws {
        try await withAuthApp { app in
            let user = try await makeUser(app, email: "import-race@example.com")
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            let body = #"{"workouts":[\#((1...3).map { #"{"healthUUID":"\#(UUID())","healthWorkoutType":"running","performedAt":"2026-11-2\#($0)T07:00:00Z","durationMin":30,"kcal":250}"# }.joined(separator: ","))]}"#
            let tester = try app.testing()
            @Sendable func send() async throws -> (HTTPStatus, Int) {
                var outcome: (HTTPStatus, Int) = (.internalServerError, -1)
                try await tester.test(.POST, "appios/activities/import", beforeRequest: { req in
                    req.headers.contentType = .json
                    req.body = ByteBuffer(string: body)
                    req.headers.bearerAuthorization = .init(token: t)
                }, afterResponse: { res in
                    outcome = (res.status, (try? res.content.decode(ActivityImportResultDTO.self).imported) ?? -1)
                })
                return outcome
            }
            async let a = send()
            async let b = send()
            async let c = send()
            let outcomes = try await [a, b, c]
            #expect(outcomes.allSatisfy { $0.0 == .ok })
            #expect(outcomes.map(\.1).reduce(0, +) == 3)
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity") == 3)
            // L'erreur de la base nomme bien l'index que ActivityService reconnaît
            let existing = try #require(try await Activity.query(on: app.db).first())
            let error = await #expect(throws: (any Error).self) {
                try await Activity(activityTypeID: ActivityRef.run, performedAt: Self.now, performedOn: LocalDate("2026-12-02")!,
                                   durationMin: 10, kcal: nil, kcalStatus: .unknown, source: .health, healthUUID: existing.healthUUID,
                                   userID: try user.requireID(), now: Self.now).create(on: app.db)
            }
            #expect(String(reflecting: error).contains("uq_activity_health"))
        }
    }

    /// Rejoue la suppression d'un type par le back-office (verrou exclusif, puis DELETE, comme
    /// `AdminActivityTypeService.delete`) dans une transaction tenue 500 ms, pendant que `write` envoie sa requête :
    /// la requête part une fois le verrou pris et doit voir la suppression, jamais l'erreur 1452 de la clé étrangère.
    func deletingType<T>(_ app: Application, _ typeID: UUID, during write: () async throws -> T) async throws -> T {
        let (locked, signal) = AsyncStream<Void>.makeStream()
        async let deletion: Void = app.db.transaction { db in
            let sql = db as! any SQLDatabase
            _ = try await sql.raw("""
                SELECT id_activity_type FROM activity_type WHERE id_activity_type = \(bind: typeID) FOR UPDATE
                """).first()
            signal.yield()
            try await Task.sleep(for: .milliseconds(500))
            try await sql.raw("DELETE FROM activity_type WHERE id_activity_type = \(bind: typeID)").run()
        }
        for await _ in locked { break }
        let result = try await write()
        try await deletion
        return result
    }

    @Test("Type d'activité supprimé pendant une création ou un import de séance : 404 ou séance écartée, jamais 500 (M4)")
    func activityTypeDeletedDuringWrite() async throws {
        try await withAuthApp { app in
            let sql = app.db as! any SQLDatabase
            let admin = try await makeUser(app, email: "admin-types@example.com", role: .admin)
            let ta = try token(app, for: admin)
            let user = try await makeUser(app, email: "type-supprime@example.com")
            let t = try token(app, for: user)
            try await grantConsent(app, token: t)
            func newType(_ code: String) async throws -> UUID {
                let res = try await call(app, .POST, "backoffice/activity-types", #"""
                    {"compendiumCode":"\#(code)","nameFr":"Type neuf","nameEn":"New type","met":3,"activityCategoryID":"\#(ActivityRef.cardio)"}
                    """#, token: ta)
                #expect(res.status == .created, "\(res.body.string)")
                return try #require(UUID(uuidString: try jsonObject(res)["id"] as? String ?? ""))
            }

            // Création : le type disparaît entre la lecture et l'insertion → 404 du contrat (avant la correction : 500)
            let fresh = try await newType("99100")
            let created = try await deletingType(app, fresh) {
                try await call(app, .POST, "appios/activities", activityBody(fresh, at: "2026-12-01T07:00:00Z", minutes: 30), token: t)
            }
            #expect(created.status == .notFound && reason(created) == ActivitiesError.typeNotFound.reason, "\(created.body.string)")
            #expect(try await count(app, "SELECT COUNT(*) AS n FROM activity") == 0)

            // Import de Santé : le type de « running » disparaît → séance écartée comme sans équivalent (avant : 500)
            let running = try #require(try await sql.raw("""
                SELECT id_activity_type FROM activity_type WHERE compendium_code = \(bind: HealthWorkoutMapping.compendiumCodes["running"]!)
                """).first()?.decode(column: "id_activity_type", as: UUID.self))
            let imported = try await deletingType(app, running) {
                try await call(app, .POST, "appios/activities/import", #"""
                    {"workouts":[{"healthUUID":"\#(UUID())","healthWorkoutType":"running","performedAt":"2026-12-01T07:00:00Z","durationMin":30,"kcal":250}]}
                    """#, token: t)
            }
            #expect(imported.status == .ok, "\(imported.body.string)")
            let result = try imported.content.decode(ActivityImportResultDTO.self)
            #expect(result.skippedUnmapped == 1 && result.imported == 0)

            // Par les vraies routes, simultanément : la séance passe et le type est archivé, ou le type part et 404
            let tester = try app.testing()
            for round in 0..<5 {
                let typeID = try await newType("9920\(round)")
                async let deletion = sendStatus(tester, .DELETE, "backoffice/activity-types/\(typeID)", nil, token: ta)
                async let creation = sendStatus(tester, .POST, "appios/activities",
                                                activityBody(typeID, at: "2026-12-01T07:00:00Z", minutes: 30), token: t)
                let (deleted, createdStatus) = try await (deletion, creation)
                #expect(deleted == .ok, "tour \(round)")
                #expect([.created, .notFound].contains(createdStatus), "tour \(round) : \(createdStatus)")
                let remaining = try await count(app, "SELECT COUNT(*) AS n FROM activity_type WHERE id_activity_type = \(bind: typeID) AND is_archived")
                #expect(remaining == (createdStatus == .created ? 1 : 0), "tour \(round)")
            }
        }
    }

    @Test("Formule MET : (MET − 1) × poids × heures, arrondi de stockage à 2 décimales, 0,5 vers le haut")
    func activityMETFormula() {
        #expect(ActivityService.estimatedKcal(met: dec("9.3"), weightKg: dec("70"), durationMin: 30) == dec("290.5"))
        // (4,8 − 1) × 70,15 × 7 / 60 = 31,09983… → 31,10
        #expect(ActivityService.estimatedKcal(met: dec("4.8"), weightKg: dec("70.15"), durationMin: 7) == dec("31.1"))
        // (2,3 − 1) × 61,5 × 1 / 60 = 1,3325 → 1,33
        #expect(ActivityService.estimatedKcal(met: dec("2.3"), weightKg: dec("61.5"), durationMin: 1) == dec("1.33"))
        // (6 − 1) × 60,3 × 1 / 60 = 5,025 → 5,03 (0,5 vers le haut)
        #expect(ActivityService.estimatedKcal(met: dec("6"), weightKg: dec("60.3"), durationMin: 1) == dec("5.03"))
        #expect(ActivityService.estimatedKcal(met: dec("11.8"), weightKg: dec("300"), durationMin: 600) == 5000)
    }
}
