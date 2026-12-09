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

    // Relecture du lot C (C6, C7) : le contenu des textes, pas seulement leur présence.
    // Lecture : copie sur le serveur ZakFit, avec l'accord santé. Écriture : l'énergie active est nommée.
    @Test func frenchHealthUsageDescriptionsSayServerConsentAndEnergy() throws {
        let info = try #require(Bundle.main.infoDictionary)
        let share = try #require(info["NSHealthShareUsageDescription"] as? String)
        let update = try #require(info["NSHealthUpdateUsageDescription"] as? String)
        #expect(share.contains("serveur ZakFit"))
        #expect(share.contains("accord santé"))
        #expect(update.contains("énergie active"))
    }

    @Test func englishHealthUsageDescriptionsSayServerConsentAndEnergy() throws {
        let path = try #require(Bundle.main.path(forResource: "InfoPlist", ofType: "strings", inDirectory: nil, forLocalization: "en"))
        let strings = try #require(NSDictionary(contentsOfFile: path) as? [String: String])
        let share = try #require(strings["NSHealthShareUsageDescription"])
        let update = try #require(strings["NSHealthUpdateUsageDescription"])
        #expect(share.contains("ZakFit server"))
        #expect(share.contains("health consent"))
        #expect(update.contains("active energy"))
    }
}
