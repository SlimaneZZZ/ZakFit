import Fluent
import Foundation
import SQLKit

/// Pesées de l'utilisateur (RG13, RG33, RG39), seulement avec un consentement actif (RG10).
/// Les écritures prennent le verrou du compte puis recalculent l'objectif par GoalService (RG34, RG52) :
/// un retrait du consentement simultané (RG11) attend, et ne laisse derrière lui ni pesée ni version calculée.
enum WeighInService {
    /// RG13
    static let weightRange: ClosedRange<Decimal> = 30...300

    // MARK: - Lecture

    /// UC22, UC29 : pesées de la plage par date croissante, jamais les pesées ignorées
    static func list(user: User, from: LocalDate, to: LocalDate, on db: any Database) async throws -> [WeighInResponseDTO] {
        let userID = try user.requireID()
        guard try await ConsentService.activeConsent(userID: userID, on: db) != nil else { throw HealthError.consentRequired }
        return try await WeighIn.query(on: db)
            .filter(\.$userID == userID)
            .filter(\.$isIgnored == false)
            .filter(\.$weighedOn >= from)
            .filter(\.$weighedOn <= to)
            .sort(\.$weighedOn, .ascending)
            .all()
            .map(response)
    }

    /// RG39 : le poids courant est celui de la dernière pesée non ignorée, toutes dates confondues
    static func currentWeight(userID: UUID, on db: any Database) async throws -> Decimal? {
        try await latest(userID: userID, on: db)?.weightKg
    }

    // MARK: - Écriture

    /// UC22, RG13, RG39 : 201 pour une pesée créée (ou qui remplace une pesée importée ignorée), 200 pour une
    /// pesée du jour remplacée après confirmation, 409 sans confirmation.
    static func create(_ dto: CreateWeighInDTO, user: User, now: Date,
                       on database: any Database) async throws -> (weighIn: WeighInResponseDTO, replaced: Bool) {
        guard weightRange.contains(dto.weightKg) else { throw WeighInsError.invalidWeight }
        guard dto.weighedOn <= LocalDate(now, in: user.zone) else { throw WeighInsError.futureDay }
        let weight = dto.weightKg.rounded(scale: 2)
        let userID = try user.requireID()
        do {
            return try await database.transaction { db in
                try await ConsentService.lockAccount(userID: userID, on: db)
                guard try await ConsentService.activeConsent(userID: userID, on: db) != nil else { throw HealthError.consentRequired }
                // RG33 : un identifiant Santé ne sert qu'une fois, comparé aux seules pesées du compte (RG09).
                // La pesée du jour, qui va être remplacée, n'est pas comptée.
                if let healthUUID = dto.healthUUID {
                    let taken = try await WeighIn.query(on: db)
                        .filter(\.$userID == userID)
                        .filter(\.$healthUUID == healthUUID)
                        .filter(\.$weighedOn != dto.weighedOn)
                        .count()
                    guard taken == 0 else { throw WeighInsError.healthUUIDTaken }
                }
                let existing = try await WeighIn.query(on: db)
                    .filter(\.$userID == userID)
                    .filter(\.$weighedOn == dto.weighedOn)
                    .first()
                let weighIn: WeighIn
                var replaced = false
                if let existing {
                    // Une pesée importée ignorée ne compte pas ; une autre se remplace seulement après confirmation
                    if !existing.isIgnored {
                        guard dto.replaceExisting == true else { throw WeighInsError.dayTaken }
                        replaced = true
                    }
                    existing.weightKg = weight
                    existing.source = .manual
                    existing.healthUUID = dto.healthUUID
                    existing.isIgnored = false
                    existing.createdAt = now
                    try await existing.save(on: db)
                    weighIn = existing
                } else {
                    weighIn = WeighIn(weighedOn: dto.weighedOn, weightKg: weight, source: .manual,
                                      healthUUID: dto.healthUUID, userID: userID, now: now)
                    try await weighIn.create(on: db)
                }
                try await GoalService.recompute(user: user, now: now, on: db)
                return (try response(weighIn), replaced)
            }
        } catch where String(reflecting: error).contains("uq_weigh_in_day") {
            // Filet de sécurité : le verrou du compte fait déjà passer les écritures l'une après l'autre
            throw WeighInsError.dayTaken
        }
    }

    /// UC22, RG33, RG39 : une pesée saisie est supprimée ; une pesée importée est marquée ignorée et son poids
    /// effacé (minimisation). Le poids courant redevient celui de la pesée précédente, l'objectif est recalculé.
    static func delete(weighInID: UUID, user: User, now: Date, on database: any Database) async throws {
        let userID = try user.requireID()
        try await database.transaction { db in
            try await ConsentService.lockAccount(userID: userID, on: db)
            guard let weighIn = try await WeighIn.query(on: db)
                .filter(\.$id == weighInID)
                .filter(\.$userID == userID)
                .filter(\.$isIgnored == false)
                .first() else { throw WeighInsError.notFound }
            switch weighIn.source {
            case .manual:
                try await weighIn.delete(on: db)
            case .health:
                weighIn.isIgnored = true
                weighIn.weightKg = nil
                try await weighIn.save(on: db)
            }
            try await GoalService.recompute(user: user, now: now, on: db)
        }
    }

    // MARK: - Import de Santé (UC26, RG33, RG39)

    /// Consentement actif exigé (409). Chaque pesée passe les contrôles dans l'ordre du contrat : écrite par ZakFit,
    /// jour ignoré, jour saisi, jour déjà importé, puis poids et jour. Un élément invalide est compté dans
    /// `rejected` sans faire échouer le lot. Une seconde pesée du même jour dans le lot est un doublon (hypothèse H15).
    static func importWeighIns(_ dto: ImportHealthWeighInsDTO, user: User, now: Date,
                               on database: any Database) async throws -> WeighInImportResultDTO {
        guard (1...500).contains(dto.weighIns.count) else { throw WeighInsError.invalidImportSize }
        let userID = try user.requireID()
        let today = LocalDate(now, in: user.zone)
        return try await database.transaction { db in
            try await ConsentService.lockAccount(userID: userID, on: db)
            guard try await ConsentService.activeConsent(userID: userID, on: db) != nil else { throw HealthError.consentRequired }

            // État connu des pesées du compte, et seulement du compte (RG09)
            let rows = try await WeighIn.query(on: db).filter(\.$userID == userID).all()
            var byDay: [LocalDate: WeighIn] = [:]
            var ownUUIDs: Set<UUID> = []
            var ignoredUUIDs: Set<UUID> = []
            var importedUUIDs: Set<UUID> = []
            for row in rows {
                byDay[row.weighedOn] = row
                guard let uuid = row.healthUUID else { continue }
                if row.source == .manual {
                    ownUUIDs.insert(uuid)
                } else if row.isIgnored {
                    ignoredUUIDs.insert(uuid)
                } else {
                    importedUUIDs.insert(uuid)
                }
            }
            let latestBefore = try await latest(userID: userID, on: db).map { ($0.weighedOn, $0.weightKg) }

            var result = WeighInImportResultDTO(received: dto.weighIns.count)
            var writtenDays: Set<LocalDate> = []
            for item in dto.weighIns {
                func reject(_ reason: String) {
                    let reference = item.healthUUID != nil ? item.healthUUIDText : item.weighedOn?.description
                    result.rejected.append(ImportRejectionDTO(reference: reference ?? "inconnue", reason: reason))
                }
                guard let healthUUID = item.healthUUID else {
                    reject("L'identifiant Santé (healthUUID) est absent ou n'est pas un UUID.")
                    continue
                }
                // 1 : écrite par ZakFit
                if ownUUIDs.contains(healthUUID) {
                    result.skippedOwnSource += 1
                    continue
                }
                guard let day = item.weighedOn else {
                    reject("Le jour de la pesée (weighedOn) est absent ou mal formé.")
                    continue
                }
                if writtenDays.contains(day) {
                    result.skippedDuplicates += 1
                    continue
                }
                let existing = byDay[day]
                // 2 : jour dont la pesée importée a été supprimée, ou identifiant déjà ignoré
                if existing?.isIgnored == true || ignoredUUIDs.contains(healthUUID) {
                    result.skippedIgnored += 1
                    continue
                }
                // 3 : la saisie du jour l'emporte
                if existing?.source == .manual {
                    result.skippedManualSameDay += 1
                    continue
                }
                // 5 : poids et jour (RG13), contrôlés sur la valeur reçue
                func checkedWeight() -> Decimal? {
                    guard let weightKg = item.weightKg else {
                        reject("Le poids (weightKg) est absent ou n'est pas un nombre.")
                        return nil
                    }
                    guard weightRange.contains(weightKg) else {
                        reject(WeighInsError.invalidWeight.reason)
                        return nil
                    }
                    guard day <= today else {
                        reject(WeighInsError.futureDay.reason)
                        return nil
                    }
                    return weightKg.rounded(scale: 2)
                }
                // 4 : le même objet de Santé, déjà porté par une autre pesée du compte, quel que soit le jour (RG33).
                // Contrôlé avant la mise à jour du jour : deux pesées ne partagent jamais un identifiant (relecture, M1)
                if importedUUIDs.contains(healthUUID) && existing?.healthUUID != healthUUID {
                    result.skippedDuplicates += 1
                    continue
                }
                if let existing {
                    // 4 : pesée importée du jour, mise à jour si l'identifiant ou le poids diffère
                    if existing.healthUUID == healthUUID, let weightKg = item.weightKg,
                       existing.weightKg == weightKg.rounded(scale: 2) {
                        result.skippedDuplicates += 1
                        continue
                    }
                    guard let weight = checkedWeight() else { continue }
                    if let old = existing.healthUUID { importedUUIDs.remove(old) }
                    existing.healthUUID = healthUUID
                    existing.weightKg = weight
                    try await existing.save(on: db)
                    importedUUIDs.insert(healthUUID)
                    writtenDays.insert(day)
                    result.updated += 1
                    continue
                }
                guard let weight = checkedWeight() else { continue }
                let weighIn = WeighIn(weighedOn: day, weightKg: weight, source: .health, healthUUID: healthUUID,
                                      userID: userID, now: now)
                try await weighIn.create(on: db)
                byDay[day] = weighIn
                importedUUIDs.insert(healthUUID)
                writtenDays.insert(day)
                result.imported += 1
            }

            // RG34, RG52 : recalcul si la dernière pesée a changé
            let latestAfter = try await latest(userID: userID, on: db).map { ($0.weighedOn, $0.weightKg) }
            if latestBefore?.0 != latestAfter?.0 || latestBefore?.1 != latestAfter?.1 {
                try await GoalService.recompute(user: user, now: now, on: db)
            }
            return result
        }
    }

    // MARK: - Outils

    private static func latest(userID: UUID, on db: any Database) async throws -> WeighIn? {
        try await WeighIn.query(on: db)
            .filter(\.$userID == userID)
            .filter(\.$isIgnored == false)
            .sort(\.$weighedOn, .descending)
            .first()
    }

    private static func response(_ weighIn: WeighIn) throws -> WeighInResponseDTO {
        WeighInResponseDTO(id: try weighIn.requireID(), weighedOn: weighIn.weighedOn,
                           weightKg: weighIn.weightKg ?? 0, source: weighIn.source,
                           healthUUID: weighIn.healthUUID, createdAt: weighIn.createdAt)
    }
}
