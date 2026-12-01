import Foundation
@testable import ZakFitAPI
import Testing
import Vapor
import NIOCore

@Suite("Outils sans base")
struct SupportTests {
    @Test("LocalDate lit et écrit AAAA-MM-JJ, et refuse un jour impossible")
    func localDateText() {
        #expect(LocalDate("2026-12-01")?.description == "2026-12-01")
        #expect(LocalDate("2026-02-31") == nil)
        #expect(LocalDate("2026-1-01") == nil)
        #expect(LocalDate(year: 2028, month: 2, day: 29) != nil)
    }

    @Test("LocalDate prend le jour dans le fuseau de l'utilisateur (RG38)")
    func localDateTimeZone() {
        // 30/11/2026 à 23 h 30 UTC : déjà le 1er décembre à Paris, encore le 30 novembre à New York
        let instant = Date(timeIntervalSince1970: 1_796_081_400)
        #expect(LocalDate(instant, in: TimeZone(identifier: "UTC")!).description == "2026-11-30")
        #expect(LocalDate(instant, in: TimeZone(identifier: "Europe/Paris")!).description == "2026-12-01")
        #expect(LocalDate(instant, in: TimeZone(identifier: "America/New_York")!).description == "2026-11-30")
    }

    @Test("LocalDate se compare dans l'ordre du calendrier")
    func localDateOrder() throws {
        let a = try #require(LocalDate("2026-11-30")), b = try #require(LocalDate("2026-12-01"))
        #expect(a < b)
    }

    @Test("SQLScript découpe les instructions sans couper les chaînes qui contiennent un point-virgule")
    func scriptSplit() {
        let text = """
        -- commentaire
        SET NAMES utf8mb4;

        INSERT INTO t VALUES
          ('a ; b', 1),
          ('c', 2);
        """
        let statements = SQLScript.statements(of: text + "\nSTART TRANSACTION;\nCOMMIT;")
        // SET NAMES, START TRANSACTION et COMMIT sont ignorés
        #expect(statements.count == 1)
        #expect(statements[0].contains("'a ; b'"))
    }

    @Test("FixedClock renvoie toujours le même instant")
    func fixedClock() {
        let t = Date(timeIntervalSince1970: 0)
        #expect(FixedClock(instant: t).now() == t)
    }

    @Test("Une variable vide du .env compte comme absente")
    func emptyEnvironmentValue() {
        setenv("ZAKFIT_TEST_EMPTY", "", 1)
        setenv("ZAKFIT_TEST_SET", " valeur ", 1)
        #expect(Environment.nonEmpty("ZAKFIT_TEST_EMPTY") == nil)
        #expect(Environment.nonEmpty("ZAKFIT_TEST_SET") == "valeur")
        #expect(Environment.nonEmpty("ZAKFIT_TEST_ABSENT") == nil)
    }

    @Test("La clé de Gatekeeper ignore X-Forwarded-For et suit l'adresse réelle")
    func gatekeeperKeyIgnoresForwardedHeader() async throws {
        let app = try await Application.make(.testing)
        let remote = try SocketAddress(ipAddress: "203.0.113.7", port: 50000)
        func request(forwardedFor: String, from address: SocketAddress?) -> Request {
            Request(application: app, method: .POST, url: "/auth/login",
                    headers: [HTTPHeaders.Name.xForwardedFor.description: forwardedFor],
                    remoteAddress: address, on: app.eventLoopGroup.next())
        }
        let maker = RemoteAddressKeyMaker()
        let first = try await maker.make(for: request(forwardedFor: "198.51.100.1", from: remote)).get()
        let second = try await maker.make(for: request(forwardedFor: "198.51.100.2", from: remote)).get()
        #expect(first == "gatekeeper_203.0.113.7")
        #expect(first == second)
        await #expect(throws: (any Error).self) {
            try await maker.make(for: request(forwardedFor: "198.51.100.3", from: nil)).get()
        }
        try await app.asyncShutdown()
    }
}
