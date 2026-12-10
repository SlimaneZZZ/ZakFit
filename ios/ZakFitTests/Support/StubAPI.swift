import Foundation
import Synchronization
import Testing
@testable import ZakFit

// URLProtocol simulé. Chaque StubAPI a son propre hôte, pour que les tests parallèles ne se mélangent pas.
final class MockURLProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest) throws -> (status: Int, body: Data)

    private static let handlers = Mutex<[String: Handler]>([:])

    static func register(host: String, handler: @escaping Handler) {
        handlers.withLock { $0[host] = handler }
    }

    static func unregister(host: String) {
        handlers.withLock { $0[host] = nil }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host(),
              let handler = Self.handlers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        do {
            let (status, body) = try handler(request.withMaterializedBody())
            let response = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json; charset=utf-8"]
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

// Faux serveur : répond par le gestionnaire donné et garde les requêtes reçues.
final class StubAPI: Sendable {
    let host = "\(UUID().uuidString.lowercased()).zakfit.test"
    private let log = Mutex<[URLRequest]>([])

    init(respond: @escaping @Sendable (URLRequest) throws -> (status: Int, body: Data)) {
        MockURLProtocol.register(host: host) { [weak self] request in
            self?.log.withLock { $0.append(request) }
            return try respond(request)
        }
    }

    convenience init(status: Int, json: String) {
        self.init { _ in (status, Data(json.utf8)) }
    }

    deinit {
        MockURLProtocol.unregister(host: host)
    }

    var requests: [URLRequest] { log.withLock { $0 } }

    // Trousseau réel du simulateur, sur un service propre au test, avec un jeton déjà enregistré.
    static func keychain(token: String? = "jwt") -> KeychainService {
        let keychain = KeychainService(service: "com.zakfit.tests.\(UUID().uuidString)")
        if let token { try? keychain.saveToken(token) }
        return keychain
    }

    func client(keychain: KeychainService = StubAPI.keychain()) -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return APIClient(
            baseURL: URL(string: "http://\(host)")!,
            keychain: keychain,
            session: APIClient.makeSession(configuration: configuration)
        )
    }

    // Session ouverte hors visite : les Services appellent alors l'API simulée.
    @MainActor
    func session(keychain: KeychainService = StubAPI.keychain()) -> SessionStore {
        SessionStore(service: AuthService(apiClient: client(keychain: keychain), keychain: keychain), keychain: keychain)
    }
}

extension URLRequest {
    // Dans un URLProtocol, le corps arrive en flux : on le relit pour pouvoir l'examiner.
    func withMaterializedBody() -> URLRequest {
        guard httpBody == nil, let stream = httpBodyStream else { return self }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        stream.open()
        defer { stream.close() }
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        var copy = self
        copy.httpBody = data
        return copy
    }

    func jsonBody() throws -> [String: Any] {
        let data = try #require(httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}

enum Fixtures {
    static func profileJSON(instant: String = "2026-11-27T09:12:00Z") -> String {
        """
        {"id":"3f2b8c1e-7a4d-4e9b-9c21-5d6e8f0a1b2c","lastName":"LeBoss","firstName":"Zak",\
        "email":"zak.leboss@example.com","role":"user","status":"active","timeZone":"Europe/Paris",\
        "adultDeclaredAt":"\(instant)","healthConsentActive":false,"calorieGoalDefined":false,\
        "createdAt":"\(instant)","updatedAt":"\(instant)"}
        """
    }

    static func loginJSON(expiresAt: String, instant: String = "2026-11-27T09:12:00Z") -> String {
        """
        {"token":"jwt-from-api","expiresAt":"\(expiresAt)","user":\(profileJSON(instant: instant))}
        """
    }

    // `code` et `blockedUntil` : champs des 403 d'accès (AccessErrorMiddleware), absents par défaut.
    static func errorJSON(_ reason: String, code: String? = nil, blockedUntil: String? = nil) -> String {
        var fields = #""error":true,"reason":"\#(reason)""#
        if let code { fields += #","code":"\#(code)""# }
        if let blockedUntil { fields += #","blockedUntil":"\#(blockedUntil)""# }
        return "{\(fields)}"
    }
}
