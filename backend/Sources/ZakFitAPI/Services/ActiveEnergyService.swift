import Fluent
import Foundation

/// Énergie active importée de Santé (RG40), seulement avec un consentement actif (RG10).
/// Affichée à part, elle n'entre dans aucun calcul.
enum ActiveEnergyService {
    /// Bornes de la colonne (ck_daily_active_energy_kcal)
    static let kcalRange: ClosedRange<Decimal> = 0...10000

    /// UC26 : une valeur par jour de la plage, par date croissante
    static func list(user: User, from: LocalDate, to: LocalDate, on db: any Database) async throws -> [DailyActiveEnergyResponseDTO] {
        let userID = try user.requireID()
        guard try await ConsentService.activeConsent(userID: userID, on: db) != nil else { throw HealthError.consentRequired }
        return try await DailyActiveEnergy.query(on: db)
            .filter(\.$userID == userID)
            .filter(\.$day >= from)
            .filter(\.$day <= to)
            .sort(\.$day, .ascending)
            .all()
            .map(response)
    }

    /// UC26, RG33, RG40 : crée ou remplace la valeur de chaque jour et renseigne `importedAt`.
    /// Une valeur remplacée compte dans `updated`, même identique (hypothèse H16) ; un jour présent deux fois
    /// dans le lot est refusé à la seconde occurrence (hypothèse H15).
    static func importDays(_ dto: ImportActiveEnergyDTO, user: User, now: Date,
                           on database: any Database) async throws -> ActiveEnergyImportResultDTO {
        guard (1...400).contains(dto.days.count) else { throw WeighInsError.invalidEnergyImportSize }
        let userID = try user.requireID()
        let today = LocalDate(now, in: user.zone)
        return try await database.transaction { db in
            // Le verrou du compte fait passer l'un après l'autre deux imports simultanés et un retrait du consentement
            try await ConsentService.lockAccount(userID: userID, on: db)
            guard try await ConsentService.activeConsent(userID: userID, on: db) != nil else { throw HealthError.consentRequired }

            let days = Array(Set(dto.days.compactMap(\.day)))
            var existing: [LocalDate: DailyActiveEnergy] = [:]
            if !days.isEmpty {
                for row in try await DailyActiveEnergy.query(on: db).filter(\.$userID == userID).filter(\.$day ~~ days).all() {
                    existing[row.day] = row
                }
            }

            var result = ActiveEnergyImportResultDTO(received: dto.days.count)
            var seen: Set<LocalDate> = []
            for item in dto.days {
                func reject(_ reason: String) {
                    result.rejected.append(ImportRejectionDTO(reference: item.dayText ?? "inconnue", reason: reason))
                }
                guard let day = item.day else {
                    reject("Le jour (day) est absent ou mal formé.")
                    continue
                }
                guard let kcal = item.kcal else {
                    reject("L'énergie (kcal) est absente ou n'est pas un nombre.")
                    continue
                }
                guard kcalRange.contains(kcal) else {
                    reject("L'énergie active doit être comprise entre 0 et 10 000 kcal.")
                    continue
                }
                guard day <= today else {
                    reject("Le jour ne peut pas être dans le futur.")
                    continue
                }
                guard seen.insert(day).inserted else {
                    reject("Ce jour est présent deux fois dans le lot.")
                    continue
                }
                if let row = existing[day] {
                    row.kcal = kcal.rounded(scale: 2)
                    row.importedAt = now
                    try await row.save(on: db)
                    result.updated += 1
                } else {
                    let row = DailyActiveEnergy(day: day, kcal: kcal.rounded(scale: 2), userID: userID, now: now)
                    try await row.create(on: db)
                    existing[day] = row
                    result.imported += 1
                }
            }
            return result
        }
    }

    private static func response(_ row: DailyActiveEnergy) throws -> DailyActiveEnergyResponseDTO {
        DailyActiveEnergyResponseDTO(id: try row.requireID(), day: row.day, kcal: row.kcal, importedAt: row.importedAt)
    }
}
