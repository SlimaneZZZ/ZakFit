import Fluent
import Vapor
import Foundation

/// Table `user`. Les dates sont écrites avec l'horloge injectée (app.clock), pas avec @Timestamp.
final class User: Model, @unchecked Sendable {
    static let schema = "user"

    @ID(custom: "id_user", generatedBy: .user)
    var id: UUID?

    @Field(key: "last_name")
    var lastName: String

    @Field(key: "first_name")
    var firstName: String

    @Field(key: "email")
    var email: String

    @Field(key: "password_hash")
    var passwordHash: String

    /// Dernier changement de mot de passe : un jeton émis avant est refusé (RG08, AccountStatusMiddleware)
    @OptionalField(key: "password_changed_at")
    var passwordChangedAt: Date?

    @Field(key: "role")
    var role: UserRole

    @Field(key: "status")
    var status: UserStatus

    @OptionalField(key: "blocked_until")
    var blockedUntil: Date?

    @Field(key: "adult_declared_at")
    var adultDeclaredAt: Date

    @Field(key: "time_zone")
    var timeZone: String

    @Field(key: "created_at")
    var createdAt: Date

    @Field(key: "updated_at")
    var updatedAt: Date

    init() {}

    init(lastName: String, firstName: String, email: String, passwordHash: String,
         adultDeclaredAt: Date, timeZone: String, now: Date) {
        self.id = UUID()
        self.lastName = lastName
        self.firstName = firstName
        self.email = email
        self.passwordHash = passwordHash
        self.passwordChangedAt = nil
        self.role = .user
        self.status = .active
        self.blockedUntil = nil
        self.adultDeclaredAt = adultDeclaredAt
        self.timeZone = timeZone
        self.createdAt = now
        self.updatedAt = now
    }
}

extension User {
    /// RG06 : un blocage dont la date de fin est passée n'est plus appliqué. Renvoie vrai si le compte a changé.
    func liftExpiredBlock(now: Date) -> Bool {
        guard status == .blocked, let until = blockedUntil, until <= now else { return false }
        status = .active
        blockedUntil = nil
        updatedAt = now
        return true
    }

    /// L'erreur 403 à renvoyer si le compte n'a pas accès (RG06), sinon nil
    var accessError: AccessError? {
        switch status {
        case .active: nil
        case .blocked: .blocked(until: blockedUntil, timeZone: timeZone)
        case .suspended: .suspended
        }
    }

    var zone: TimeZone { TimeZone(identifier: timeZone) ?? TimeZone(identifier: "Europe/Paris")! }
}

/// Le compte relu par AccountStatusMiddleware est rangé dans la requête (`req.auth.require(User.self)`)
extension User: Authenticatable {}
