import Fluent
import Foundation

/// Table `weigh_in` (RG13, RG33, RG39) : une pesée par jour local et par compte (`uq_weigh_in_day`).
/// Une pesée importée supprimée reste, marquée ignorée et sans poids, pour ne pas revenir au prochain import.
final class WeighIn: Model, @unchecked Sendable {
    static let schema = "weigh_in"

    @ID(custom: "id_weigh_in", generatedBy: .user)
    var id: UUID?

    @Field(key: "weighed_on")
    var weighedOn: LocalDate

    /// Vide seulement pour une pesée ignorée (ck_weigh_in_weight)
    @OptionalField(key: "weight_kg")
    var weightKg: Decimal?

    @Field(key: "source")
    var source: DataSource

    /// Objet de Santé : écrit par ZakFit (source manual) ou importé (source health, obligatoire)
    @OptionalField(key: "health_uuid")
    var healthUUID: UUID?

    @Field(key: "is_ignored")
    var isIgnored: Bool

    @Field(key: "created_at")
    var createdAt: Date

    @Field(key: "id_user")
    var userID: UUID

    init() {}

    init(weighedOn: LocalDate, weightKg: Decimal, source: DataSource, healthUUID: UUID?, userID: UUID, now: Date) {
        self.id = UUID()
        self.weighedOn = weighedOn
        self.weightKg = weightKg
        self.source = source
        self.healthUUID = healthUUID
        self.isIgnored = false
        self.createdAt = now
        self.userID = userID
    }
}
