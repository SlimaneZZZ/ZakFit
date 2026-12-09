import Foundation

// Séances et référentiel des activités (jalon 3, lot A). Les identifiants vont dans le chemin en minuscules.
extension APIRequest {
    // Chaque catégorie avec ses types non archivés, leur MET et leur difficulté (RG29).
    static func activityCategories() -> APIRequest {
        APIRequest(method: .get, path: "/appios/activity-categories", access: .authenticated)
    }

    // Filtres combinables et tri par liste blanche (RG32). Seuls les filtres choisis sont envoyés.
    static func activities(_ query: ActivityQuery) -> APIRequest {
        var items: [URLQueryItem] = []
        if let categoryID = query.categoryID {
            items.append(URLQueryItem(name: "activityCategoryID", value: categoryID.uuidString.lowercased()))
        }
        if let minDuration = query.minDuration {
            items.append(URLQueryItem(name: "minDuration", value: String(minDuration)))
        }
        if let from = query.from {
            items.append(URLQueryItem(name: "from", value: from.description))
        }
        if let to = query.to {
            items.append(URLQueryItem(name: "to", value: to.description))
        }
        items.append(URLQueryItem(name: "sort", value: query.sort.rawValue))
        if let language = query.language {
            items.append(URLQueryItem(name: "lang", value: language.rawValue))
        }
        items.append(URLQueryItem(name: "page", value: String(query.page)))
        items.append(URLQueryItem(name: "per", value: String(query.per)))
        return APIRequest(method: .get, path: "/appios/activities", query: items, access: .authenticated)
    }

    // Rien n'est enregistré. Sans consentement ou sans pesée : `unavailableReason` (RG10, RG31).
    static func estimateActivity(_ body: EstimateActivityRequest) -> APIRequest {
        APIRequest(method: .post, path: "/appios/activities/estimate", access: .authenticated, body: body)
    }

    // 400 : durée, date future ou kcal hors bornes (RG30, RG31). 409 : type archivé.
    static func createActivity(_ body: CreateActivityRequest) -> APIRequest {
        APIRequest(
            method: .post,
            path: "/appios/activities",
            access: .authenticated,
            body: body,
            conflictReason: .archivedActivityType
        )
    }

    // 409 : nouveau type archivé (RG29).
    static func updateActivity(id: UUID, _ body: any Encodable & Sendable) -> APIRequest {
        APIRequest(
            method: .patch,
            path: "/appios/activities/\(id.uuidString.lowercased())",
            access: .authenticated,
            body: body,
            conflictReason: .archivedActivityType
        )
    }

    // Même route, corps `healthUUID` seul : son 409 dit l'identifiant Santé déjà pris (RG33), pas un type archivé.
    static func linkActivityHealth(id: UUID, _ body: any Encodable & Sendable) -> APIRequest {
        APIRequest(
            method: .patch,
            path: "/appios/activities/\(id.uuidString.lowercased())",
            access: .authenticated,
            body: body
        )
    }

    // 204 : séance saisie supprimée, séance importée de Santé marquée ignorée (RG33).
    static func deleteActivity(id: UUID) -> APIRequest {
        APIRequest(method: .delete, path: "/appios/activities/\(id.uuidString.lowercased())", access: .authenticated)
    }
}
