// Format d'erreur de Vapor : { "error": true, "reason": "…" }, le texte en français.
struct ErrorResponse: Decodable, Sendable {
    let error: Bool
    let reason: String
}
