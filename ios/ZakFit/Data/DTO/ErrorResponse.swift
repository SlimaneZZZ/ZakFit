// Format d'erreur de Vapor : { "error": true, "reason": "…" }, le texte en français.
// Les 403 d'accès ajoutent un code lisible par la machine (AccessErrorMiddleware de l'API) :
// `code` vaut account_blocked, account_suspended ou admin_only ; `blockedUntil` (AAAA-MM-JJ) n'est
// présent que pour un blocage daté. Les deux sont absents des autres erreurs.
struct ErrorResponse: Decodable, Sendable {
    let error: Bool
    let reason: String
    let code: String?
    let blockedUntil: String?
}
