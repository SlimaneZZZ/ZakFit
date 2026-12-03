import Fluent
import Foundation

/// Table `activity` (RG29 à RG33). `performed_on` est le jour local de `performed_at`, figé à l'enregistrement (RG38).
final class Activity: Model, @unchecked Sendable {
    static let schema = "activity"

    @ID(custom: "id_activity", generatedBy: .user)
    var id: UUID?

    @Field(key: "performed_at")
    var performedAt: Date

    @Field(key: "performed_on")
    var performedOn: LocalDate

    @Field(key: "duration_min")
    var durationMin: Int

    @OptionalField(key: "kcal")
    var kcal: Decimal?

    @Field(key: "kcal_status")
    var kcalStatus: KcalStatus

    @Field(key: "source")
    var source: DataSource

    /// Objet de Santé : écrit par ZakFit (source manual) ou importé (source health), unique par utilisateur (RG33)
    @OptionalField(key: "health_uuid")
    var healthUUID: UUID?

    /// Séance importée supprimée par l'utilisateur : jamais renvoyée ni réimportée (RG33)
    @Field(key: "is_ignored")
    var isIgnored: Bool

    @Field(key: "created_at")
    var createdAt: Date

    @Field(key: "updated_at")
    var updatedAt: Date

    @Field(key: "id_user")
    var userID: UUID

    @Field(key: "id_activity_type")
    var activityTypeID: UUID

    init() {}

    init(activityTypeID: UUID, performedAt: Date, performedOn: LocalDate, durationMin: Int, kcal: Decimal?,
         kcalStatus: KcalStatus, source: DataSource, healthUUID: UUID?, userID: UUID, now: Date) {
        self.id = UUID()
        self.activityTypeID = activityTypeID
        self.performedAt = performedAt
        self.performedOn = performedOn
        self.durationMin = durationMin
        self.kcal = kcal
        self.kcalStatus = kcalStatus
        self.source = source
        self.healthUUID = healthUUID
        self.isIgnored = false
        self.createdAt = now
        self.updatedAt = now
        self.userID = userID
    }
}
