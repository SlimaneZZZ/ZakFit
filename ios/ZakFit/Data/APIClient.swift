import Foundation

// Client de l'API Vapor. Il lève une AppError, ou CancellationError si la tâche est annulée.
struct APIClient: Sendable {
    static let baseURLKey = "API_BASE_URL"

    let baseURL: URL
    private let tokenStore: any TokenStore
    private let session: URLSession

    init(baseURL: URL, tokenStore: any TokenStore, session: URLSession = APIClient.makeSession()) {
        self.baseURL = baseURL
        self.tokenStore = tokenStore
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

    func send<Response: Decodable>(_ request: APIRequest, as type: Response.Type = Response.self) async throws -> Response {
        let data = try await perform(request)
        do {
            return try Self.makeDecoder().decode(Response.self, from: data)
        } catch {
            throw AppError.server
        }
    }

    func perform(_ request: APIRequest) async throws -> Data {
        try await perform(request, retriesWithNewToken: true)
    }

    private func perform(_ request: APIRequest, retriesWithNewToken: Bool) async throws -> Data {
        var urlRequest = URLRequest(url: try url(for: request))
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")

        var sentToken: String?
        if request.access == .authenticated {
            let token: String?
            do {
                token = try tokenStore.readToken()
            } catch {
                throw AppError.secureStorage
            }
            guard let token else { throw AppError.unauthorized }
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            sentToken = token
        }

        if let body = request.body {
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

        let error = Self.error(forStatus: httpResponse.statusCode, data: data, request: request)
        if let sentToken, error.endsSession {
            // Lecture refusée avec un jeton remplacé pendant le trajet (nouveau jeton du changement de mot de passe,
            // RG08) : elle repart une fois avec le jeton actuel au lieu de fermer la session. Seulement un GET :
            // une écriture n'est jamais rejouée. L'appelant d'une session close ignore la réponse (génération).
            if retriesWithNewToken, request.method == .get, case .unauthorized = error,
               let current = try? tokenStore.readToken(), current != sentToken {
                return try await perform(request, retriesWithNewToken: false)
            }
            endSession(sentToken: sentToken)
        }
        throw error
    }

    // Chemin et paramètres réunis par URLComponents. Chaque nom et chaque valeur sont encodés à part :
    // « + », « & » ou « = » dans un texte cherché restent du texte, et les accents passent en UTF-8.
    func url(for request: APIRequest) throws -> URL {
        let url = baseURL.appending(path: request.path)
        guard !request.query.isEmpty else { return url }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw AppError.server }
        components.percentEncodedQueryItems = request.query.map { item in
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
    static func error(forStatus status: Int, data: Data, request: APIRequest) -> AppError {
        // Le corps n'est décodé qu'une fois ; illisible, il ne donne ni texte ni code.
        let body = try? JSONDecoder().decode(ErrorResponse.self, from: data)
        let reason = body?.reason
        switch status {
        case 400:
            return .validation(reason: reason)
        case 401:
            return request.access == .authenticated ? .unauthorized : .invalidCredentials
        case 403:
            return forbiddenError(reason: reason, code: body?.code, request: request)
        case 404:
            return .notFound
        case 409:
            return .conflict(reason: conflictReason(reason: reason, request: request))
        case 429:
            return .tooManyRequests
        default:
            return .server
        }
    }

    // Codes des 403 « compte bloqué ou suspendu » (AccessErrorMiddleware de l'API, recherche fiabilité § 2.4).
    // Le compte est reconnu à ce code, jamais au texte. Seuls ces 403 affichent le texte de l'API tel quel
    // (décision 4) ; tout autre 403 prend un message du catalogue. `admin_only` ne concerne que le back-office.
    static let accountRestrictionCodes: Set<String> = ["account_blocked", "account_suspended"]

    static func forbiddenError(reason: String?, code: String?, request: APIRequest) -> AppError {
        let isAccountRestriction = code.map { accountRestrictionCodes.contains($0) } ?? false
        switch request.forbiddenMeaning {
        case .actionDenied:
            // AccountStatusMiddleware passe avant la route : un compte bloqué reçoit son 403 ici aussi, et la session prend fin.
            return isAccountRestriction ? .forbidden(reason: reason) : .actionDenied
        case .unexpected:
            return .server
        case .accountRestricted:
            // Sur /auth/login, un 403 sans code vient de Gatekeeper (« Unable to verify peer ») : rien à voir avec le compte.
            if request.access == .anonymous, !isAccountRestriction {
                return .server
            }
            return .forbidden(reason: isAccountRestriction ? reason : nil)
        }
    }

    // Le 409 d'un favori (POST, PATCH) a deux causes, et l'API n'envoie aucun code : FavoriteMealsError.takenName
    // (« Tu as déjà un favori de ce nom. ») et LinesError.archivedFood, levé par NutritionLines.resolve
    // (« L'aliment « <nom> » est archivé : il ne s'ajoute plus à un repas ni à un favori. »).
    // Lecture étroite : seul ce texte exact (début et fin, nom entre les deux) donne
    // `.favoriteArchivedFood`. Tout autre 409, texte absent ou différent, garde le sens de la route.
    static let archivedFoodReasonPrefix = "L'aliment « "
    static let archivedFoodReasonSuffix = " » est archivé : il ne s'ajoute plus à un repas ni à un favori."

    static func conflictReason(reason: String?, request: APIRequest) -> ConflictReason {
        if request.conflictReason == .favoriteNameTaken, let reason,
           reason.hasPrefix(archivedFoodReasonPrefix), reason.hasSuffix(archivedFoodReasonSuffix) {
            return .favoriteArchivedFood
        }
        return request.conflictReason
    }

    // Un 401 ou un 403 « compte bloqué ou suspendu » sur une route protégée efface le jeton, sauf s'il a changé depuis l'envoi :
    // une réponse tardive ne doit pas effacer la session d'une nouvelle connexion.
    private func endSession(sentToken: String) {
        guard let current = try? tokenStore.readToken(), current == sentToken else { return }
        // Si l'effacement échoue, le prochain appel recevra le même 401 et retentera.
        try? tokenStore.deleteToken()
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

private extension AppError {
    var endsSession: Bool {
        switch self {
        case .unauthorized, .forbidden: true
        default: false
        }
    }
}
