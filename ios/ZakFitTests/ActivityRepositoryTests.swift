import Foundation
import Testing
@testable import ZakFit

struct ActivityRepositoryTests {
    private static let activityID = "7d0c3f6e-2b1a-4c8d-9e5f-0a1b2c3d4e5f"
    private static let typeID = "6e837b79-6e8c-561b-b010-d6c0967218d1"
    private static let categoryID = "0b8d2c3e-1111-4a2b-8c9d-aaaaaaaaaaaa"

    private static let activityJSON = """
        {"id":"\(activityID)","performedAt":"2026-12-08T06:30:00Z","performedOn":"2026-12-08","durationMin":45,\
        "kcal":537.84,"kcalStatus":"estimated","source":"manual","healthUUID":null,\
        "activityTypeID":"\(typeID)","activityTypeNameFr":"Course modérée (~10 km/h)","activityTypeNameEn":"Running",\
        "activityCategoryID":"\(categoryID)","activityCategoryCode":"cardio",\
        "createdAt":"2026-12-08T06:31:00Z","updatedAt":"2026-12-08T06:31:00Z"}
        """

    private func repository(_ api: StubAPI) -> APIActivityRepository {
        APIActivityRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
    }

    @Test func categoriesKeepOnlyTypesThatAreNotArchived() async throws {
        let json = """
            [{"id":"\(Self.categoryID)","code":"cardio","nameFr":"Cardio","nameEn":"Cardio","activityTypes":[\
            {"id":"\(Self.typeID)","compendiumCode":"12050","nameFr":"Course modérée","nameEn":"Running","met":9.3,\
            "difficulty":"hard","instructionsFr":null,"instructionsEn":null,"isArchived":false,\
            "activityCategoryID":"\(Self.categoryID)","muscleGroups":[]},\
            {"id":"\(UUID().uuidString)","compendiumCode":"00000","nameFr":"Ancien","nameEn":"Old","met":3,\
            "difficulty":"easy","instructionsFr":null,"instructionsEn":null,"isArchived":true,\
            "activityCategoryID":"\(Self.categoryID)","muscleGroups":[]}]}]
            """
        let api = StubAPI(status: 200, json: json)
        let categories = try await repository(api).categories()

        #expect(api.requests.first?.url?.path() == "/appios/activity-categories")
        let category = try #require(categories.first)
        #expect(category.code == "cardio")
        #expect(category.types.count == 1)
        #expect(category.types.first?.met == Decimal(string: "9.3"))
        #expect(category.types.first?.difficulty == .hard)
        #expect(category.types.first?.compendiumCode == "12050")
    }

    // Oracle : `sort=duration` est bien envoyé, avec les filtres choisis seulement.
    @Test func listSendsFiltersAndSort() async throws {
        let api = StubAPI(status: 200, json: #"{"items":[\#(Self.activityJSON)],"metadata":{"page":2,"per":20,"total":21}}"#)
        let query = ActivityQuery(
            categoryID: UUID(uuidString: Self.categoryID), from: LocalDate("2026-11-09"), to: nil,
            minDuration: 30, sort: .duration, language: .fr, page: 2, per: 20
        )
        let page = try await repository(api).activities(query)

        let url = try #require(api.requests.first?.url)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(url.path() == "/appios/activities")
        #expect(values == [
            "activityCategoryID": Self.categoryID, "minDuration": "30", "from": "2026-11-09",
            "sort": "duration", "lang": "fr", "page": "2", "per": "20",
        ])
        #expect(page.total == 21)
        #expect(!page.hasMore)
        let activity = try #require(page.items.first)
        #expect(activity.kcal == Decimal(string: "537.84"))
        #expect(activity.kcalStatus == .estimated)
        #expect(activity.performedOn == LocalDate("2026-12-08"))
        #expect(activity.categoryCode == "cardio")
    }

    @Test func defaultListSendsOnlySortAndPage() async throws {
        let api = StubAPI(status: 200, json: #"{"items":[],"metadata":{"page":1,"per":20,"total":0}}"#)
        _ = try await repository(api).activities(ActivityQuery())
        let query = try #require(api.requests.first?.url?.query())
        #expect(query == "sort=date_desc&page=1&per=20")
    }

    @Test func estimateSendsTypeAndDurationAndReadsReason() async throws {
        let json = """
            {"kcal":null,"kcalStatus":"unknown","met":9.3,"weightKg":null,"durationMin":45,\
            "unavailableReason":"no_consent","outsideFormulaAgeRange":false}
            """
        let api = StubAPI(status: 200, json: json)
        let typeID = try #require(UUID(uuidString: Self.typeID))
        let estimate = try await repository(api).estimate(typeID: typeID, durationMin: 45)

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/appios/activities/estimate")
        let body = try request.jsonBody()
        #expect((body["activityTypeID"] as? String)?.lowercased() == Self.typeID)
        #expect(body["durationMin"] as? Int == 45)
        #expect(estimate.unavailableReason == .noConsent)
        #expect(estimate.kcal == nil)
    }

    // kcal vide : la clé n'est pas envoyée, l'API estime (RG31).
    @Test func createWithoutKcalDoesNotSendIt() async throws {
        let api = StubAPI(status: 201, json: Self.activityJSON)
        let typeID = try #require(UUID(uuidString: Self.typeID))
        let start = try Date("2026-12-08T06:30:00Z", strategy: .iso8601)
        let activity = try await repository(api).createActivity(ActivityDraft(typeID: typeID, performedAt: start, durationMin: 45))

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/appios/activities")
        let body = try request.jsonBody()
        #expect(Set(body.keys) == ["activityTypeID", "performedAt", "durationMin"])
        #expect(body["performedAt"] as? String == "2026-12-08T06:30:00Z")
        #expect(activity.id == UUID(uuidString: Self.activityID))
    }

    @Test func createWithKcalSendsIt() async throws {
        let api = StubAPI(status: 201, json: Self.activityJSON)
        let typeID = try #require(UUID(uuidString: Self.typeID))
        _ = try await repository(api).createActivity(ActivityDraft(typeID: typeID, performedAt: .now, durationMin: 45, kcal: 400))
        let body = try #require(api.requests.first).jsonBody()
        #expect((body["kcal"] as? NSNumber)?.intValue == 400)
    }

    @Test func archivedTypeConflictHasItsOwnMessage() async throws {
        let api = StubAPI(status: 409, json: Fixtures.errorJSON("Ce type d'activité est archivé : choisis-en un autre."))
        let typeID = try #require(UUID(uuidString: Self.typeID))
        await #expect(throws: AppError.conflict(reason: .archivedActivityType)) {
            _ = try await repository(api).createActivity(ActivityDraft(typeID: typeID, performedAt: .now, durationMin: 45))
        }
    }

    // PATCH : champs changés seulement ; calories vidées = `kcal: null` explicite.
    @Test func updateSendsChangedFieldsAndExplicitNullForReestimate() async throws {
        let api = StubAPI(status: 200, json: Self.activityJSON)
        let id = try #require(UUID(uuidString: Self.activityID))
        _ = try await repository(api).updateActivity(id: id, ActivityChanges(durationMin: 60, kcal: .reestimate))

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.path() == "/appios/activities/\(Self.activityID)")
        let body = try request.jsonBody()
        #expect(Set(body.keys) == ["durationMin", "kcal"])
        #expect(body["kcal"] is NSNull)
        #expect(body["durationMin"] as? Int == 60)
    }

    @Test func updateWithUnchangedKcalDoesNotSendIt() async throws {
        let api = StubAPI(status: 200, json: Self.activityJSON)
        let id = try #require(UUID(uuidString: Self.activityID))
        _ = try await repository(api).updateActivity(id: id, ActivityChanges(kcal: .entered(250)))
        _ = try await repository(api).updateActivity(id: id, ActivityChanges(durationMin: 30))

        let bodies = try api.requests.map { try $0.jsonBody() }
        #expect(Set(bodies[0].keys) == ["kcal"])
        #expect((bodies[0]["kcal"] as? NSNumber)?.intValue == 250)
        #expect(Set(bodies[1].keys) == ["durationMin"])
    }

    @Test func linkSendsOnlyTheHealthUUID() async throws {
        let api = StubAPI(status: 200, json: Self.activityJSON)
        let id = try #require(UUID(uuidString: Self.activityID))
        let healthUUID = UUID()
        _ = try await repository(api).linkHealthWorkout(activityID: id, healthUUID: healthUUID)

        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "PATCH")
        let body = try request.jsonBody()
        #expect(Set(body.keys) == ["healthUUID"])
        #expect((body["healthUUID"] as? String)?.uppercased() == healthUUID.uuidString)
    }

    // Réserve m2 du lot A : le 409 du lien Santé (UUID déjà pris, RG33) n'est pas lu comme un type archivé.
    @Test func linkConflictIsNotAnArchivedType() async throws {
        let api = StubAPI(status: 409, json: Fixtures.errorJSON("Cet identifiant Santé est déjà utilisé."))
        let id = try #require(UUID(uuidString: Self.activityID))
        await #expect(throws: AppError.conflict(reason: .other)) {
            _ = try await repository(api).linkHealthWorkout(activityID: id, healthUUID: UUID())
        }
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.path() == "/appios/activities/\(Self.activityID)")
    }

    @Test func deleteUsesTheActivityPath() async throws {
        let api = StubAPI(status: 204, json: "")
        let id = try #require(UUID(uuidString: Self.activityID))
        try await repository(api).deleteActivity(id: id)
        let request = try #require(api.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path() == "/appios/activities/\(Self.activityID)")
    }
}
