import Fluent
import Foundation

/// Table `health_consent` (RG10, RG11). La colonne générée `active_flag` n'est pas déclarée :
/// la base la calcule, et l'index unique `uq_health_consent_active` garantit un seul consentement actif.
final class HealthConsent: Model, @unchecked Sendable {
    static let schema = "health_consent"

    @ID(custom: "id_health_consent", generatedBy: .user)
    var id: UUID?

    @Field(key: "text_version")
    var textVersion: String

    @Field(key: "granted_at")
    var grantedAt: Date

    @OptionalField(key: "withdrawn_at")
    var withdrawnAt: Date?

    @Field(key: "id_user")
    var userID: UUID

    init() {}

    init(textVersion: String, grantedAt: Date, userID: UUID) {
        self.id = UUID()
        self.textVersion = textVersion
        self.grantedAt = grantedAt
        self.withdrawnAt = nil
        self.userID = userID
    }
}
