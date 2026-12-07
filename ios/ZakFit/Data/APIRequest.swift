// Description d'un appel à l'API. Le sens des 401, des 403 et des 409 dépend de la route : il est porté ici.
struct APIRequest: Sendable {
    enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
        case patch = "PATCH"
        case delete = "DELETE"
    }

    enum Access: Sendable {
        // Route publique (/auth) : pas de jeton, un 401 veut dire « identifiants invalides ».
        case anonymous
        // Route protégée (/appios) : jeton Bearer, un 401 veut dire « session expirée ».
        case authenticated
    }

    // Sens d'un 403 sur cette route (backend : AccountStatusMiddleware, FoodsError, Gatekeeper).
    enum ForbiddenMeaning: Sendable {
        // Compte bloqué ou suspendu : tout /appios (AccountStatusMiddleware) et POST /auth/login.
        // Sur /appios, la session prend fin.
        case accountRestricted
        // Refus métier : l'action est interdite, la session continue (aliment de base sur /appios/foods).
        case actionDenied
        // Aucun 403 documenté (inscription) : seul Gatekeeper peut en renvoyer un.
        case unexpected
    }

    let method: Method
    let path: String
    let access: Access
    let body: (any Encodable & Sendable)?
    let conflictReason: ConflictReason
    let forbiddenMeaning: ForbiddenMeaning

    init(
        method: Method,
        path: String,
        access: Access,
        body: (any Encodable & Sendable)? = nil,
        conflictReason: ConflictReason = .other,
        forbiddenMeaning: ForbiddenMeaning = .accountRestricted
    ) {
        self.method = method
        self.path = path
        self.access = access
        self.body = body
        self.conflictReason = conflictReason
        self.forbiddenMeaning = forbiddenMeaning
    }
}

extension APIRequest {
    static func register(_ body: RegisterRequest) -> APIRequest {
        APIRequest(
            method: .post,
            path: "/auth/register",
            access: .anonymous,
            body: body,
            conflictReason: .emailTaken,
            forbiddenMeaning: .unexpected
        )
    }

    static func logIn(_ body: LoginRequest) -> APIRequest {
        APIRequest(method: .post, path: "/auth/login", access: .anonymous, body: body)
    }

    static func profile() -> APIRequest {
        APIRequest(method: .get, path: "/appios/profile", access: .authenticated)
    }

    static func healthConsents() -> APIRequest {
        APIRequest(method: .get, path: "/appios/health-consents", access: .authenticated)
    }

    static func grantHealthConsent(_ body: GrantHealthConsentRequest) -> APIRequest {
        APIRequest(
            method: .post,
            path: "/appios/health-consents",
            access: .authenticated,
            body: body,
            conflictReason: .healthConsentAlreadyActive
        )
    }
}
