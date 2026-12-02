import Vapor

/// Routes /backoffice : réservées au rôle administrateur du compte relu en base (RG44),
/// jamais à un rôle lu dans le jeton. Placé après AccountStatusMiddleware.
struct AdminMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard let user = request.auth.get(User.self) else {
            throw AccessError.unauthorized
        }
        guard user.role == .admin else {
            throw AccessError.adminOnly
        }
        return try await next.respond(to: request)
    }
}
