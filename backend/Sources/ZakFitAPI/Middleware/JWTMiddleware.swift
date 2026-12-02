import JWT
import Vapor

/// Vérifie le jeton (signature et expiration de 7 jours) et range son contenu dans la requête.
/// Jeton absent, invalide ou expiré : 401 (RG05).
struct JWTMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard let token = request.headers.bearerAuthorization?.token else {
            throw AccessError.unauthorized
        }
        let payload: UserPayload
        do {
            payload = try request.jwt.verify(token, as: UserPayload.self)
            try payload.exp.verifyNotExpired(currentDate: request.application.clock.now())
        } catch {
            throw AccessError.unauthorized
        }
        request.auth.login(payload)
        return try await next.respond(to: request)
    }
}
