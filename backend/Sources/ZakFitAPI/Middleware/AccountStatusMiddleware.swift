import Fluent
import JWT
import SQLKit
import Vapor

/// Relit le compte en base à chaque requête protégée (RG05, RG06, RG08) :
/// - jeton sans date d'émission (émis avant le 09/12) : 401 ;
/// - compte supprimé depuis l'émission du jeton : 401 ;
/// - jeton émis avant le dernier changement de mot de passe : 401 ;
/// - blocage échu : levé ici, à la première requête qui suit ;
/// - compte bloqué ou suspendu : 403, même avec un jeton valide.
/// Le compte relu est rangé dans la requête : les controllers le lisent avec `req.auth.require(User.self)`.
struct AccountStatusMiddleware: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard let payload = request.auth.get(UserPayload.self), let userID = payload.userID,
              let issuedAt = payload.iat?.value,
              var user = try await User.find(userID, on: request.db) else {
            throw AccessError.unauthorized
        }
        // Avant la levée d'un blocage : un jeton révoqué ne doit rien changer en base
        if let changedAt = user.passwordChangedAt, Self.isIssued(issuedAt, before: changedAt) {
            throw AccessError.unauthorized
        }
        let now = request.application.clock.now()
        if user.status == .blocked, let until = user.blockedUntil, until <= now {
            guard let reread = try await User.liftExpiredBlock(userID: userID, now: now, on: request.db) else {
                throw AccessError.unauthorized
            }
            user = reread
        }
        if let error = user.accessError {
            throw error
        }
        request.auth.login(user)
        return try await next.respond(to: request)
    }

    /// Comparaison à la seconde (RG08) : un jeton émis dans la même seconde que le changement reste valable.
    /// Celui que renvoie le changement de mot de passe porte exactement la date écrite en base.
    static func isIssued(_ issuedAt: Date, before passwordChangedAt: Date) -> Bool {
        issuedAt.timeIntervalSince1970.rounded(.down) < passwordChangedAt.timeIntervalSince1970.rounded(.down)
    }
}
