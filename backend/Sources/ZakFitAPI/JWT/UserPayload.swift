import Foundation
import JWT
import Vapor

/// Contenu du jeton : l'identifiant de l'utilisateur et l'expiration, rien d'autre (RG05).
/// Le rôle et le statut sont relus en base à chaque requête (AccountStatusMiddleware, AdminMiddleware).
struct UserPayload: JWTPayload, Authenticatable {
    static let lifetime: TimeInterval = 7 * 24 * 3600

    var sub: SubjectClaim
    var exp: ExpirationClaim

    init(userID: UUID, issuedAt: Date) {
        self.sub = SubjectClaim(value: userID.uuidString)
        self.exp = ExpirationClaim(value: issuedAt.addingTimeInterval(Self.lifetime))
    }

    var userID: UUID? { UUID(uuidString: sub.value) }

    /// La signature est vérifiée par JWTKit. L'expiration est contrôlée dans JWTMiddleware avec l'horloge
    /// injectée (app.clock) : ici, verifyNotExpired() lirait l'heure système et fausserait les tests.
    func verify(using signer: JWTSigner) throws {}
}
