import Foundation
import Testing

// Bundle.main est le bundle de l'app, hôte des tests unitaires.
struct InfoPlistTests {
    @Test func apiBaseURLIsReadFromAppInfoPlist() throws {
        let value = try #require(Bundle.main.object(forInfoDictionaryKey: "API_BASE_URL") as? String)
        let url = try #require(URL(string: value))
        #expect(url.scheme == "http")
        #expect(url.host() == "localhost")
        #expect(url.port == 8080)
    }

    @Test func transportSecurityOnlyAllowsLocalNetworking() throws {
        let ats = try #require(Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Bool])
        #expect(ats == ["NSAllowsLocalNetworking": true])
    }

    // HealthKit refuse l'autorisation sans ces deux textes (lot HealthKit du jalon 3).
    // Ils disent que les données sont copiées sur le serveur ZakFit, avec l'accord santé, et pour rien d'autre.
    @Test func healthUsageDescriptionsArePresent() throws {
        let share = try #require(Bundle.main.object(forInfoDictionaryKey: "NSHealthShareUsageDescription") as? String)
        let update = try #require(Bundle.main.object(forInfoDictionaryKey: "NSHealthUpdateUsageDescription") as? String)
        #expect(!share.isEmpty)
        #expect(!update.isEmpty)
    }
}
