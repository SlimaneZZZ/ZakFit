import Fluent
import Foundation

/// Table `daily_active_energy` (RG40) : énergie active de Santé, une valeur par jour local (`uq_daily_active_energy`).
/// Affichée à part, elle n'entre dans aucun calcul.
final class DailyActiveEnergy: Model, @unchecked Sendable {
    static let schema = "daily_active_energy"

    @ID(custom: "id_daily_active_energy", generatedBy: .user)
    var id: UUID?

    @Field(key: "day")
    var day: LocalDate

    @Field(key: "kcal")
    var kcal: Decimal

    @Field(key: "imported_at")
    var importedAt: Date

    @Field(key: "id_user")
    var userID: UUID

    init() {}

    init(day: LocalDate, kcal: Decimal, userID: UUID, now: Date) {
        self.id = UUID()
        self.day = day
        self.kcal = kcal
        self.importedAt = now
        self.userID = userID
    }
}
