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
}
