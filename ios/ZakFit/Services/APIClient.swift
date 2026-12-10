import Foundation

// Client de l'API Vapor. Il lève une AppError, ou CancellationError si la tâche est annulée.
struct APIClient {
    static let baseURLKey = "API_BASE_URL"

    let baseURL: URL
    private let keychain: KeychainService
    private let session: URLSession

    init(baseURL: URL, keychain: KeychainService, session: URLSession = APIClient.makeSession()) {
        self.baseURL = baseURL
        self.keychain = keychain
        self.session = session
    }

    // Adresse lue dans l'Info.plist, qui la reprend du .xcconfig.
    static func baseURL(in bundle: Bundle) -> URL? {
        guard let value = bundle.object(forInfoDictionaryKey: baseURLKey) as? String,
              let url = URL(string: value), url.scheme != nil, url.host() != nil else { return nil }
        return url
    }

    // Session éphémère, sans cache ni cookies : aucune réponse de l'API n'est écrite sur le disque.
    static func makeSession(configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration)
    }

    // Envoie la requête et décode la réponse JSON dans le type attendu (même forme que dans LineUp).
    // `conflictReason` : sens d'un 409 sur cette route, car l'API n'envoie pas de code.
    func request<T: Decodable>(
        path: String,
        method: HTTPMethod = .get,
        query: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        conflictReason: ConflictReason = .other
    ) async throws -> T {
        let data = try await perform(path: path, method: method, query: query, body: body, conflictReason: conflictReason)
        do {
            return try Self.makeDecoder().decode(T.self, from: data)
        } catch {
            throw AppError.server
        }
    }

    // Envoie la requête, vérifie le statut HTTP et rend les données brutes (204 sans corps).
    @discardableResult
    func perform(
        path: String,
        method: HTTPMethod = .get,
        query: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        conflictReason: ConflictReason = .other
    ) async throws -> Data {
        var urlRequest = URLRequest(url: try url(path: path, query: query))
        urlRequest.httpMethod = method.rawValue
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")

        // /auth (inscription, connexion) est public. Tout /appios demande le jeton du Trousseau.
        var sentToken: String?
        if !Self.isPublic(path) {
            let token: String?
            do {
                token = try keychain.readToken()
            } catch {
                throw AppError.secureStorage
            }
            guard let token else { throw AppError.unauthorized }
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            sentToken = token
        }

        if let body {
            do {
                urlRequest.httpBody = try Self.makeEncoder().encode(body)
            } catch {
                throw AppError.server
            }
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AppError.network
        }

        guard let httpResponse = response as? HTTPURLResponse else { throw AppError.server }
        if (200..<300).contains(httpResponse.statusCode) { return data }

        let error = Self.error(forStatus: httpResponse.statusCode, data: data, path: path, conflictReason: conflictReason)
        // Un 401 ou un 403 « compte » sur une route protégée : la session est finie, le jeton est effacé.
        if let sentToken, error.endsSession {
            endSession(sentToken: sentToken)
        }
        throw error
    }

    static func isPublic(_ path: String) -> Bool {
        path.hasPrefix("/auth/")
    }

    // Chemin et paramètres réunis par URLComponents. Chaque nom et chaque valeur sont encodés à part :
    // « + », « & » ou « = » dans un texte cherché restent du texte, et les accents passent en UTF-8.
    func url(path: String, query: [URLQueryItem] = []) throws -> URL {
        let url = baseURL.appending(path: path)
        guard !query.isEmpty else { return url }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw AppError.server }
        components.percentEncodedQueryItems = query.map { item in
            URLQueryItem(name: Self.encodeQueryComponent(item.name), value: item.value.map(Self.encodeQueryComponent))
        }
        guard let result = components.url else { throw AppError.server }
        return result
    }

    // Seuls les caractères non réservés (RFC 3986) restent tels quels.
    private static let queryAllowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encodeQueryComponent(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? ""
    }

    // Correspondance statut → AppError. Le 401 et le 403 changent de sens selon la route (contrat du socle).
    static func error(forStatus status: Int, data: Data, path: String, conflictReason: ConflictReason = .other) -> AppError {
        // Le corps n'est décodé qu'une fois ; illisible, il ne donne ni texte ni code.
        let body = try? JSONDecoder().decode(ErrorResponse.self, from: data)
        let reason = body?.reason
        switch status {
        case 400:
            return .validation(reason: reason)
        case 401:
            return isPublic(path) ? .invalidCredentials : .unauthorized
        case 403:
            return forbiddenError(reason: reason, code: body?.code, path: path)
        case 404:
            return .notFound
        case 409:
            return .conflict(reason: favoriteConflictReason(text: reason, conflictReason: conflictReason))
        case 429:
            return .tooManyRequests
        default:
            return .server
        }
    }

    // Codes des 403 « compte bloqué ou suspendu » (AccountStatusMiddleware de l'API). Le compte est reconnu à ce code,
    // jamais au texte. Seuls ces 403 affichent le texte de l'API tel quel (décision 4). `admin_only` ne concerne que
    // le back-office.
    static let accountRestrictionCodes: Set<String> = ["account_blocked", "account_suspended"]

    // Sens d'un 403 selon la route (backend : AccountStatusMiddleware, FoodsError, Gatekeeper).
    static func forbiddenError(reason: String?, code: String?, path: String) -> AppError {
        let isAccountRestriction = code.map { accountRestrictionCodes.contains($0) } ?? false
        if isPublic(path) {
            // Connexion : compte bloqué ou suspendu. Sans code, ou à l'inscription, le 403 vient de Gatekeeper
            // (« Unable to verify peer ») : rien à voir avec le compte.
            return isAccountRestriction && path == "/auth/login" ? .forbidden(reason: reason) : .server
        }
        // AccountStatusMiddleware passe avant toute route /appios : la session prend fin, avec le texte de l'API.
        if isAccountRestriction { return .forbidden(reason: reason) }
        // /appios/foods : refus métier (aliment de base en lecture seule), la session continue.
        if path.hasPrefix("/appios/foods") { return .actionDenied }
        // Tout autre 403 de /appios ferme la session, sans afficher le texte de l'API.
        return .forbidden(reason: nil)
    }

    // Le 409 d'un favori (POST, PATCH) a deux causes, et l'API n'envoie aucun code : FavoriteMealsError.takenName
    // (« Tu as déjà un favori de ce nom. ») et LinesError.archivedFood, levé par NutritionLines.resolve
    // (« L'aliment « <nom> » est archivé : il ne s'ajoute plus à un repas ni à un favori. »).
    // Lecture étroite : seul ce texte exact (début et fin, nom entre les deux) donne
    // `.favoriteArchivedFood`. Tout autre 409, texte absent ou différent, garde le sens de la route.
    static let archivedFoodReasonPrefix = "L'aliment « "
    static let archivedFoodReasonSuffix = " » est archivé : il ne s'ajoute plus à un repas ni à un favori."

    static func favoriteConflictReason(text: String?, conflictReason: ConflictReason) -> ConflictReason {
        if conflictReason == .favoriteNameTaken, let text,
           text.hasPrefix(archivedFoodReasonPrefix), text.hasSuffix(archivedFoodReasonSuffix) {
            return .favoriteArchivedFood
        }
        return conflictReason
    }

    // Efface le jeton, sauf s'il a changé depuis l'envoi (nouvelle connexion, nouveau mot de passe) :
    // une réponse tardive ne doit pas effacer le jeton d'une autre session.
    private func endSession(sentToken: String) {
        guard let current = try? keychain.readToken(), current == sentToken else { return }
        // Si l'effacement échoue, le prochain appel recevra le même 401 et retentera.
        try? keychain.deleteToken()
    }

    // L'API envoie ses instants sans fractions de seconde ; on accepte aussi les fractions.
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? Date(text, strategy: .iso8601) {
                return date
            }
            if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Instant ISO 8601 attendu : \(text)")
        }
        return decoder
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

// Méthodes HTTP de l'API.
enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

private extension AppError {
    var endsSession: Bool {
        switch self {
        case .unauthorized, .forbidden: true
        default: false
        }
    }
}
