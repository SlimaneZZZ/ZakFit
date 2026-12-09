import Foundation

// Description d'un appel à l'API. Le sens des 401, des 403 et des 409 dépend de la route : il est porté ici.
struct APIRequest: Sendable {
    enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
        case put = "PUT"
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
        // Seul le 403 de AccountStatusMiddleware, reconnu à son code (account_blocked, account_suspended),
        // y met fin (APIClient.forbiddenError).
        case actionDenied
        // Aucun 403 documenté (inscription) : seul Gatekeeper peut en renvoyer un.
        case unexpected
    }

    let method: Method
    let path: String
    // Paramètres de requête, dans l'ordre d'envoi. Les valeurs sont encodées par APIClient.
    let query: [URLQueryItem]
    let access: Access
    let body: (any Encodable & Sendable)?
    let conflictReason: ConflictReason
    let forbiddenMeaning: ForbiddenMeaning

    init(
        method: Method,
        path: String,
        query: [URLQueryItem] = [],
        access: Access,
        body: (any Encodable & Sendable)? = nil,
        conflictReason: ConflictReason = .other,
        forbiddenMeaning: ForbiddenMeaning = .accountRestricted
    ) {
        self.method = method
        self.path = path
        self.query = query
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

// Repas, aliments et jour (sprint Repas). Les identifiants vont dans le chemin en minuscules.
extension APIRequest {
    // 403 métier possible sur /appios/foods (aliment de base en lecture seule) : il garde la session (I1).
    static func searchFoods(_ search: FoodSearchQuery) -> APIRequest {
        var query: [URLQueryItem] = []
        if let text = search.text {
            query.append(URLQueryItem(name: "search", value: text))
        }
        query.append(URLQueryItem(name: "includeIncompatible", value: search.includeIncompatible ? "true" : "false"))
        // Absent vaut false pour l'API : on ne l'envoie que pour « Mes aliments ».
        if search.onlyCustom {
            query.append(URLQueryItem(name: "onlyCustom", value: "true"))
        }
        if let foodGroupID = search.foodGroupID {
            query.append(URLQueryItem(name: "foodGroupID", value: foodGroupID.uuidString.lowercased()))
        }
        if let language = search.language {
            query.append(URLQueryItem(name: "lang", value: language.rawValue))
        }
        query.append(URLQueryItem(name: "page", value: String(search.page)))
        query.append(URLQueryItem(name: "per", value: String(search.per)))
        return APIRequest(
            method: .get,
            path: "/appios/foods",
            query: query,
            access: .authenticated,
            forbiddenMeaning: .actionDenied
        )
    }

    static func food(id: UUID) -> APIRequest {
        APIRequest(
            method: .get,
            path: "/appios/foods/\(id.uuidString.lowercased())",
            access: .authenticated,
            forbiddenMeaning: .actionDenied
        )
    }

    static func allergens() -> APIRequest {
        APIRequest(method: .get, path: "/appios/allergens", access: .authenticated)
    }

    static func meals(on day: LocalDate) -> APIRequest {
        APIRequest(
            method: .get,
            path: "/appios/meals",
            query: [URLQueryItem(name: "date", value: day.description)],
            access: .authenticated
        )
    }

    static func meal(id: UUID) -> APIRequest {
        APIRequest(method: .get, path: "/appios/meals/\(id.uuidString.lowercased())", access: .authenticated)
    }

    // 409 : un aliment de la liste est archivé (RG22).
    static func createMeal(_ body: CreateMealRequest) -> APIRequest {
        APIRequest(method: .post, path: "/appios/meals", access: .authenticated, body: body, conflictReason: .archivedFood)
    }

    // 409 : une ligne ajoutée porte un aliment archivé (RG22).
    static func updateMeal(id: UUID, _ body: UpdateMealRequest) -> APIRequest {
        APIRequest(
            method: .put,
            path: "/appios/meals/\(id.uuidString.lowercased())",
            access: .authenticated,
            body: body,
            conflictReason: .archivedFood
        )
    }

    // 204 sans corps.
    static func deleteMeal(id: UUID) -> APIRequest {
        APIRequest(method: .delete, path: "/appios/meals/\(id.uuidString.lowercased())", access: .authenticated)
    }

    static func foodGroups() -> APIRequest {
        APIRequest(method: .get, path: "/appios/food-groups", access: .authenticated)
    }

    // Aliment personnalisé (UC13). 400 : un contrôle RG18 ou RG21 a échoué, avec un `reason` précis.
    static func createFood(_ body: CreateCustomFoodRequest) -> APIRequest {
        APIRequest(method: .post, path: "/appios/foods", access: .authenticated, body: body, forbiddenMeaning: .actionDenied)
    }

    // 200 { id, outcome } : supprimé, ou archivé s'il sert déjà (RG22). 403 métier sur un aliment de base.
    static func deleteFood(id: UUID) -> APIRequest {
        APIRequest(
            method: .delete,
            path: "/appios/foods/\(id.uuidString.lowercased())",
            access: .authenticated,
            forbiddenMeaning: .actionDenied
        )
    }

    // Favoris (UC15, UC17) : triés par nom.
    static func favoriteMeals() -> APIRequest {
        APIRequest(method: .get, path: "/appios/favorite-meals", access: .authenticated)
    }

    // Lignes recalculées avec les valeurs actuelles, pour préremplir un repas.
    static func favoriteMeal(id: UUID) -> APIRequest {
        APIRequest(method: .get, path: "/appios/favorite-meals/\(id.uuidString.lowercased())", access: .authenticated)
    }

    // 409 : nom déjà pris. L'autre cause, un aliment archivé depuis l'affichage (les lignes déjà connues comme
    // archivées sont retirées avant l'envoi), se lit dans le texte : APIClient.conflictReason.
    static func createFavoriteMeal(_ body: CreateFavoriteMealRequest) -> APIRequest {
        APIRequest(
            method: .post,
            path: "/appios/favorite-meals",
            access: .authenticated,
            body: body,
            conflictReason: .favoriteNameTaken
        )
    }

    // 409 : nom déjà pris. L'app n'envoie que le nom : l'aliment archivé ne peut pas répondre ici, mais il serait lu pareil.
    static func renameFavoriteMeal(id: UUID, _ body: RenameFavoriteMealRequest) -> APIRequest {
        APIRequest(
            method: .patch,
            path: "/appios/favorite-meals/\(id.uuidString.lowercased())",
            access: .authenticated,
            body: body,
            conflictReason: .favoriteNameTaken
        )
    }

    // 204 sans corps.
    static func deleteFavoriteMeal(id: UUID) -> APIRequest {
        APIRequest(method: .delete, path: "/appios/favorite-meals/\(id.uuidString.lowercased())", access: .authenticated)
    }

    // Jour futur : 400. L'app borne le jour à aujourd'hui dans le fuseau du profil.
    static func historyDay(_ date: LocalDate) -> APIRequest {
        APIRequest(method: .get, path: "/appios/history/days/\(date.description)", access: .authenticated)
    }
}
