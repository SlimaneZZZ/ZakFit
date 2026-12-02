import Fluent
import Vapor

/// Relit le compte en base à chaque requête protégée (RG05, RG06) :
/// - compte supprimé depuis l'émission du jeton : 401 ;
/// - blocage échu : levé ici, à la première requête qui suit ;
/// - compte bloqué ou suspendu : 403, même avec un jeton valide.
/// Le compte relu est rangé dans la requête : les controllers le lisent avec `req.auth.require(User.self)`.
struct AccountStatusMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard let payload = request.auth.get(UserPayload.self), let userID = payload.userID,
              let user = try await User.find(userID, on: request.db) else {
            throw AccessError.unauthorized
        }
        if user.liftExpiredBlock(now: request.application.clock.now()) {
            try await user.save(on: request.db)
        }
        if let error = user.accessError {
            throw error
        }
        request.auth.login(user)
        return try await next.respond(to: request)
    }
}
