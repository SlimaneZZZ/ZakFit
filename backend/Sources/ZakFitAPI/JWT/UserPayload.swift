import Foundation
import JWT
import Vapor

/// Contenu du jeton : l'identifiant de l'utilisateur, la date d'émission et l'expiration, rien d'autre (RG05).
/// Le rôle et le statut sont relus en base à chaque requête (AccountStatusMiddleware, AdminMiddleware).
/// La date d'émission sert à refuser un jeton émis avant le dernier changement de mot de passe (RG08).
struct UserPayload: JWTPayload, Authenticatable {
    static let lifetime: TimeInterval = 7 * 24 * 3600

    var sub: SubjectClaim
    var exp: ExpirationClaim
    /// Facultatif au décodage : un jeton émis avant le 09/12 n'en a pas, et AccountStatusMiddleware le refuse (401).
    var iat: IssuedAtClaim?

    init(userID: UUID, issuedAt: Date) {
        self.sub = SubjectClaim(value: userID.uuidString)
        self.exp = ExpirationClaim(value: issuedAt.addingTimeInterval(Self.lifetime))
        self.iat = IssuedAtClaim(value: issuedAt)
    }

    var userID: UUID? { UUID(uuidString: sub.value) }

    /// La signature est vérifiée par JWTKit. L'expiration est contrôlée dans JWTMiddleware avec l'horloge
    /// injectée (app.clock) : ici, verifyNotExpired() lirait l'heure système et fausserait les tests.
    func verify(using signer: JWTSigner) throws {}
}
