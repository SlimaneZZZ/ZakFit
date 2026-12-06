import Fluent
import Foundation
import SQLKit

/// Filtres, tri et page de la liste des séances (UC10, RG32)
struct ActivityFilter: Sendable {
    let activityTypeID: UUID?
    let activityCategoryID: UUID?
    let minDuration: Int?
    let from: LocalDate?
    let to: LocalDate?
    let sort: ActivitySort
    let lang: FoodSearch.Lang
    let page: Int
    let per: Int
}

/// Séances de l'utilisateur (RG29 à RG33, RG38). Une séance d'un autre, ou ignorée, répond 404 (RG09, RG33).
enum ActivityService {
    // MARK: - Lecture

    /// UC10, RG32, RG33 : les séances ignorées ne sont jamais renvoyées
    static func list(_ filter: ActivityFilter, user: User, on db: any Database) async throws -> PageDTO<ActivityResponseDTO> {
        let sql = db as! any SQLDatabase
        let userID = try user.requireID()
        var conditions: SQLQueryString = "a.id_user = \(bind: userID) AND a.is_ignored = FALSE"
        if let typeID = filter.activityTypeID { conditions += " AND a.id_activity_type = \(bind: typeID)" }
        if let categoryID = filter.activityCategoryID { conditions += " AND t.id_activity_category = \(bind: categoryID)" }
        if let minDuration = filter.minDuration { conditions += " AND a.duration_min >= \(bind: minDuration)" }
        // Jours locaux figés à l'enregistrement (RG38)
        if let from = filter.from { conditions += " AND a.performed_on >= \(bind: from)" }
        if let to = filter.to { conditions += " AND a.performed_on <= \(bind: to)" }

        let total = try await sql.raw("SELECT COUNT(*) AS n \(joins) WHERE \(conditions)")
            .first()?.decode(column: "n", as: Int.self) ?? 0

        // Tri tiré d'une liste fermée, jamais du texte de la requête ; l'identifiant départage les égalités
        let typeName: SQLQueryString = filter.lang == .en ? "t.name_en" : "t.name_fr"
        let order: SQLQueryString = switch filter.sort {
        case .dateDesc: "a.performed_at DESC, a.id_activity DESC"
        case .dateAsc: "a.performed_at ASC, a.id_activity ASC"
        case .type: "\(typeName) ASC, a.performed_at DESC, a.id_activity DESC"
        case .duration: "a.duration_min DESC, a.performed_at DESC, a.id_activity DESC"
        }
        let rows = try await sql.raw("""
            SELECT \(columns) \(joins) WHERE \(conditions)
            ORDER BY \(order)
            LIMIT \(bind: filter.per) OFFSET \(bind: (filter.page - 1) * filter.per)
            """).all()
        return PageDTO(items: try rows.map(response), metadata: .init(page: filter.page, per: filter.per, total: total))
    }

    /// UC10, UC11, RG09
    static func show(activityID: UUID, user: User, on db: any Database) async throws -> ActivityResponseDTO {
        try await response(activityID: activityID, userID: try user.requireID(), on: db)
    }

    // MARK: - Estimation (RG10, RG31, 02-formules.md §6)

    struct Estimation: Sendable {
        let kcal: Decimal?
        let status: KcalStatus
        let weightKg: Decimal?
        let reason: EstimateUnavailableReason?
    }

    /// UC09 : rien n'est enregistré. Un type archivé reste estimable : seule sa saisie est refusée.
    static func estimate(_ dto: EstimateActivityDTO, user: User, now: Date, on db: any Database) async throws -> ActivityEstimateResponseDTO {
        let userID = try user.requireID()
        try checkDuration(dto.durationMin)
        guard let type = try await activityType(dto.activityTypeID, on: db) else { throw ActivitiesError.typeNotFound }
        let estimation = try await estimation(met: type.met, durationMin: dto.durationMin, userID: userID, on: db)
        // RG12 : le Compendium adulte vaut pour les 19 à 59 ans ; l'âge vient de l'année de naissance du profil
        let birthYear = try await (db as! any SQLDatabase).raw("""
            SELECT birth_year FROM health_profile WHERE id_user = \(bind: userID)
            """).first()?.decode(column: "birth_year", as: Int?.self)
        let age = birthYear.map { LocalDate(now, in: user.zone).year - $0 }
        return ActivityEstimateResponseDTO(
            kcal: estimation.kcal, kcalStatus: estimation.status, met: type.met, weightKg: estimation.weightKg,
            durationMin: dto.durationMin, unavailableReason: estimation.reason,
            outsideFormulaAgeRange: age.map { $0 < 19 || $0 > 59 } ?? false)
    }

    /// Estimation si le consentement est actif et qu'une pesée non ignorée existe, sinon `unknown` avec la raison
    static func estimation(met: Decimal, durationMin: Int, userID: UUID, on db: any Database) async throws -> Estimation {
        guard try await ConsentService.activeConsent(userID: userID, on: db) != nil else {
            return Estimation(kcal: nil, status: .unknown, weightKg: nil, reason: .noConsent)
        }
        return estimation(met: met, durationMin: durationMin, weightKg: try await lastWeight(userID: userID, on: db))
    }

    /// Le consentement est déjà contrôlé : il ne reste que le poids
    static func estimation(met: Decimal, durationMin: Int, weightKg: Decimal?) -> Estimation {
        guard let weightKg else { return Estimation(kcal: nil, status: .unknown, weightKg: nil, reason: .noWeight) }
        return Estimation(kcal: estimatedKcal(met: met, weightKg: weightKg, durationMin: durationMin),
                          status: .estimated, weightKg: weightKg, reason: nil)
    }

    /// (MET − 1) × poids × heures, sans arrondi intermédiaire, puis arrondi de stockage à 2 décimales.
    /// Le résultat est borné à 5 000 kcal, le maximum de RG31 et de la colonne (contrainte ck_activity_kcal).
    static func estimatedKcal(met: Decimal, weightKg: Decimal, durationMin: Int) -> Decimal {
        let kcal = ((met - 1) * weightKg * Decimal(durationMin) / 60).rounded(scale: 2)
        return min(kcal, 5000)
    }

    /// RG39 : le poids courant est celui de la dernière pesée non ignorée
    private static func lastWeight(userID: UUID, on db: any Database) async throws -> Decimal? {
        try await (db as! any SQLDatabase).raw("""
            SELECT weight_kg FROM weigh_in
            WHERE id_user = \(bind: userID) AND is_ignored = FALSE AND weight_kg IS NOT NULL
            ORDER BY weighed_on DESC LIMIT 1
            """).first()?.decode(column: "weight_kg", as: Decimal?.self)
    }

    // MARK: - Écriture

    /// UC08, UC09, RG29 à RG31, RG38. Le compte est verrouillé le temps de l'écriture : un retrait du consentement
    /// simultané (RG11) attend, et ne laisse pas derrière lui des kcal estimées à partir du poids.
    static func create(_ dto: CreateActivityDTO, user: User, now: Date, on database: any Database) async throws -> ActivityResponseDTO {
        let userID = try user.requireID()
        try checkDuration(dto.durationMin)
        try checkStart(dto.performedAt, now: now)
        let entered = try dto.kcal.map(checkedKcal)
        return try await uniqueHealthUUID {
            try await database.transaction { db in
                try await ConsentService.lockAccount(userID: userID, on: db)
                let type = try await usableType(dto.activityTypeID, on: db)
                if let healthUUID = dto.healthUUID { try await checkHealthUUIDIsFree(healthUUID, userID: userID, on: db) }
                let outcome = if let entered {
                    Estimation(kcal: entered, status: .entered, weightKg: nil, reason: nil)
                } else {
                    try await estimation(met: type.met, durationMin: dto.durationMin, userID: userID, on: db)
                }
                let activity = Activity(
                    activityTypeID: type.id, performedAt: dto.performedAt,
                    performedOn: LocalDate(dto.performedAt, in: user.zone), durationMin: dto.durationMin,
                    kcal: outcome.kcal, kcalStatus: outcome.status, source: .manual, healthUUID: dto.healthUUID,
                    userID: userID, now: now)
                try await activity.create(on: db)
                return try await response(activityID: try activity.requireID(), userID: userID, on: db)
            }
        }
    }

    /// UC11, US10, RG29 à RG31, RG38. Champs absents inchangés ; les contrôles de RG30 sont rejoués.
    /// - `kcal` avec une valeur : saisies ; `kcal: null` : nouvelle estimation, ou `unknown` ;
    /// - type ou durée changés sur des kcal estimées : nouvelle estimation ;
    /// - `performedAt` changé : `performed_on` recalculé dans le fuseau actuel du profil.
    static func update(activityID: UUID, _ dto: UpdateActivityDTO, user: User, now: Date,
                       on database: any Database) async throws -> ActivityResponseDTO {
        guard !dto.isEmpty else { throw ActivitiesError.emptyUpdate }
        let userID = try user.requireID()
        return try await uniqueHealthUUID {
            try await database.transaction { db in
                try await ConsentService.lockAccount(userID: userID, on: db)
                let activity = try await ownActivity(activityID, userID: userID, lock: true, on: db)

                var typeChanged = false
                switch dto.activityTypeID {
                case .absent: break
                case .null: throw ActivitiesError.nullField("activityTypeID")
                case .value(let typeID):
                    // Le type actuel, même archivé depuis, reste accepté ; un nouveau type doit être utilisable
                    if typeID != activity.activityTypeID {
                        activity.activityTypeID = try await usableType(typeID, on: db).id
                        typeChanged = true
                    }
                }

                var durationChanged = false
                switch dto.durationMin {
                case .absent: break
                case .null: throw ActivitiesError.nullField("durationMin")
                case .value(let duration):
                    try checkDuration(duration)
                    durationChanged = duration != activity.durationMin
                    activity.durationMin = duration
                }

                switch dto.performedAt {
                case .absent: break
                case .null: throw ActivitiesError.nullField("performedAt")
                case .value(let performedAt):
                    try checkStart(performedAt, now: now)
                    if performedAt != activity.performedAt {
                        activity.performedAt = performedAt
                        activity.performedOn = LocalDate(performedAt, in: user.zone)
                    }
                }

                // RG33 : l'identifiant Santé d'une séance importée sert à ne pas la réimporter, il ne change pas
                switch dto.healthUUID {
                case .absent: break
                case .null:
                    guard activity.source == .manual else { throw ActivitiesError.importedHealthUUIDLocked }
                    activity.healthUUID = nil
                case .value(let healthUUID):
                    if healthUUID != activity.healthUUID {
                        guard activity.source == .manual else { throw ActivitiesError.importedHealthUUIDLocked }
                        try await checkHealthUUIDIsFree(healthUUID, userID: userID, on: db)
                        activity.healthUUID = healthUUID
                    }
                }

                let reestimate: Bool
                switch dto.kcal {
                case .value(let kcal):
                    activity.kcal = try checkedKcal(kcal)
                    activity.kcalStatus = .entered
                    reestimate = false
                case .null:
                    reestimate = true
                case .absent:
                    reestimate = activity.kcalStatus == .estimated && (typeChanged || durationChanged)
                }
                if reestimate {
                    guard let type = try await activityType(activity.activityTypeID, on: db) else { throw ActivitiesError.typeNotFound }
                    let outcome = try await estimation(met: type.met, durationMin: activity.durationMin, userID: userID, on: db)
                    activity.kcal = outcome.kcal
                    activity.kcalStatus = outcome.status
                }

                activity.updatedAt = now
                try await activity.save(on: db)
                return try await response(activityID: activityID, userID: userID, on: db)
            }
        }
    }

    /// UC11, RG33. Une séance saisie est supprimée. Une séance importée est marquée ignorée et ses kcal effacées
    /// (minimisation) : elle n'est plus renvoyée et ne revient pas au prochain import.
    static func delete(activityID: UUID, user: User, now: Date, on database: any Database) async throws {
        let userID = try user.requireID()
        try await database.transaction { db in
            let activity = try await ownActivity(activityID, userID: userID, lock: true, on: db)
            switch activity.source {
            case .manual:
                try await activity.delete(on: db)
            case .health:
                activity.isIgnored = true
                activity.kcal = nil
                activity.kcalStatus = .unknown
                activity.updatedAt = now
                try await activity.save(on: db)
            }
        }
    }

    // MARK: - Import de Santé (UC26, RG33)

    /// Ce qu'on sait déjà d'un identifiant Santé chez l'utilisateur
    private enum KnownHealthUUID {
        case ownSource, ignored, imported
    }

    /// Consentement actif exigé (409). Chaque séance passe les contrôles dans l'ordre du contrat :
    /// écrite par ZakFit, ignorée, déjà importée, type sans équivalent, puis durée, date et kcal.
    /// Un élément invalide est compté dans `rejected` sans faire échouer le lot.
    static func importWorkouts(_ dto: ImportHealthActivitiesDTO, user: User, now: Date,
                               on database: any Database) async throws -> ActivityImportResultDTO {
        guard (1...500).contains(dto.workouts.count) else { throw ActivitiesError.invalidImportSize }
        let userID = try user.requireID()
        let zone = user.zone
        return try await database.transaction { db in
            let sql = db as! any SQLDatabase
            // Le verrou du compte fait passer l'un après l'autre deux imports simultanés et un retrait du consentement
            try await ConsentService.lockAccount(userID: userID, on: db)
            guard try await ConsentService.activeConsent(userID: userID, on: db) != nil else {
                throw HealthError.consentRequired
            }

            var known: [UUID: KnownHealthUUID] = [:]
            let uuids = Array(Set(dto.workouts.compactMap(\.healthUUID)))
            if !uuids.isEmpty {
                for row in try await sql.raw("""
                    SELECT health_uuid, source, is_ignored FROM activity
                    WHERE id_user = \(bind: userID) AND health_uuid IN (\(binds: uuids))
                    """).all() {
                    known[try row.decode(column: "health_uuid", as: UUID.self)] = try knownState(row)
                }
            }
            // Types des séances du lot, verrouillés en partage comme à la saisie : une suppression simultanée attend,
            // ou passe avant et la séance est écartée comme sans équivalent (jamais l'erreur de clé étrangère).
            // Le verrou est pris par la clé primaire, comme celui de la suppression : verrouiller par l'index du code
            // croiserait les verrous du DELETE (interblocage observé le 04/12)
            var types: [String: TypeRow] = [:]
            let codes = Array(Set(dto.workouts.compactMap { $0.healthWorkoutType.flatMap { HealthWorkoutMapping.compendiumCodes[$0] } }))
            let typeIDs = codes.isEmpty ? [] : try await sql.raw("""
                SELECT id_activity_type FROM activity_type WHERE compendium_code IN (\(binds: codes))
                """).all().map { try $0.decode(column: "id_activity_type", as: UUID.self) }
            if !typeIDs.isEmpty {
                for row in try await sql.raw("""
                    SELECT id_activity_type, compendium_code, met, is_archived FROM activity_type
                    WHERE id_activity_type IN (\(binds: typeIDs)) LOCK IN SHARE MODE
                    """).all() {
                    let type = try typeRow(row)
                    types[try row.decode(column: "compendium_code", as: String.self)] = type
                }
            }
            let weight = try await lastWeight(userID: userID, on: db)

            var result = ActivityImportResultDTO(received: dto.workouts.count)
            for workout in dto.workouts {
                func reject(_ reason: String) {
                    let day = workout.performedAt.map { LocalDate($0, in: zone).description }
                    let reference = workout.healthUUID != nil ? workout.healthUUIDText : day
                    result.rejected.append(ImportRejectionDTO(reference: reference ?? "inconnue", reason: reason))
                }
                guard let healthUUID = workout.healthUUID else {
                    reject("L'identifiant Santé (healthUUID) est absent ou n'est pas un UUID.")
                    continue
                }
                // 1 à 3 : écrite par ZakFit, ignorée, déjà importée (y compris plus haut dans le même lot)
                if let state = known[healthUUID] {
                    count(state, in: &result)
                    continue
                }
                guard let workoutType = workout.healthWorkoutType else {
                    reject("Le type de séance (healthWorkoutType) est absent.")
                    continue
                }
                // 4 : type sans équivalent dans la table, ou retiré du référentiel
                guard let code = HealthWorkoutMapping.compendiumCodes[workoutType], let type = types[code], !type.isArchived else {
                    result.skippedUnmapped += 1
                    continue
                }
                // 5 : RG30 et RG31
                guard let performedAt = workout.performedAt else {
                    reject("Le début de la séance (performedAt) est absent ou mal formé.")
                    continue
                }
                guard let duration = workout.durationMin, (1...600).contains(duration) else {
                    reject(ActivitiesError.invalidDuration.reason)
                    continue
                }
                guard performedAt <= now else {
                    reject(ActivitiesError.futureStart.reason)
                    continue
                }
                var entered: Decimal?
                if let kcal = workout.kcal { entered = try? checkedKcal(kcal) }
                guard !workout.kcalIsMalformed, (workout.kcal == nil) == (entered == nil) else {
                    reject(ActivitiesError.invalidKcal.reason)
                    continue
                }
                // 6 : importée, kcal estimées comme à la saisie si Santé n'en donne pas
                let outcome = if let entered {
                    Estimation(kcal: entered, status: .entered, weightKg: nil, reason: nil)
                } else {
                    estimation(met: type.met, durationMin: duration, weightKg: weight)
                }
                let activity = Activity(
                    activityTypeID: type.id, performedAt: performedAt, performedOn: LocalDate(performedAt, in: zone),
                    durationMin: duration, kcal: outcome.kcal, kcalStatus: outcome.status, source: .health,
                    healthUUID: healthUUID, userID: userID, now: now)
                do {
                    try await activity.create(on: db)
                } catch where String(reflecting: error).contains("uq_activity_health") {
                    // Écriture concurrente du même identifiant : l'index unique tranche, l'élément est écarté.
                    // MariaDB n'annule que l'instruction refusée, la transaction continue.
                    let row = try await sql.raw("""
                        SELECT source, is_ignored FROM activity WHERE id_user = \(bind: userID) AND health_uuid = \(bind: healthUUID)
                        """).first()
                    let state = try row.map(knownState) ?? .imported
                    known[healthUUID] = state
                    count(state, in: &result)
                    continue
                }
                known[healthUUID] = .imported
                result.imported += 1
            }
            return result
        }
    }

    private static func knownState(_ row: any SQLRow) throws -> KnownHealthUUID {
        if try row.decode(column: "source", as: DataSource.self) == .manual { return .ownSource }
        return try row.decode(column: "is_ignored", as: Bool.self) ? .ignored : .imported
    }

    private static func count(_ state: KnownHealthUUID, in result: inout ActivityImportResultDTO) {
        switch state {
        case .ownSource: result.skippedOwnSource += 1
        case .ignored: result.skippedIgnored += 1
        case .imported: result.skippedDuplicates += 1
        }
    }

    // MARK: - Contrôles

    /// RG30 : durée entière de 1 à 600 minutes
    private static func checkDuration(_ duration: Int) throws {
        guard (1...600).contains(duration) else { throw ActivitiesError.invalidDuration }
    }

    /// RG30 : le début de la séance n'est pas dans le futur
    private static func checkStart(_ performedAt: Date, now: Date) throws {
        guard performedAt <= now else { throw ActivitiesError.futureStart }
    }

    /// RG31 : de 0 à 5 000 kcal, stockées à 2 décimales
    private static func checkedKcal(_ kcal: Decimal) throws -> Decimal {
        guard kcal >= 0, kcal <= 5000 else { throw ActivitiesError.invalidKcal }
        return kcal.rounded(scale: 2)
    }

    /// RG33 : un identifiant Santé n'est enregistré qu'une fois par utilisateur
    private static func checkHealthUUIDIsFree(_ healthUUID: UUID, userID: UUID, on db: any Database) async throws {
        let taken = try await (db as! any SQLDatabase).raw("""
            SELECT COUNT(*) AS n FROM activity WHERE id_user = \(bind: userID) AND health_uuid = \(bind: healthUUID)
            """).first()?.decode(column: "n", as: Int.self) ?? 0
        guard taken == 0 else { throw ActivitiesError.healthUUIDTaken }
    }

    /// Une écriture simultanée du même identifiant Santé : l'index unique de la base tranche, 409 et jamais 500
    private static func uniqueHealthUUID<T>(_ write: () async throws -> T) async throws -> T {
        do {
            return try await write()
        } catch where String(reflecting: error).contains("uq_activity_health") {
            throw ActivitiesError.healthUUIDTaken
        }
    }

    // MARK: - Outils

    private struct TypeRow: Sendable {
        let id: UUID
        let met: Decimal
        let isArchived: Bool
    }

    private static func typeRow(_ row: any SQLRow) throws -> TypeRow {
        TypeRow(id: try row.decode(column: "id_activity_type", as: UUID.self),
                met: try row.decode(column: "met", as: Decimal.self),
                isArchived: try row.decode(column: "is_archived", as: Bool.self))
    }

    private static func activityType(_ typeID: UUID, lock: Bool = false, on db: any Database) async throws -> TypeRow? {
        let lockClause: SQLQueryString = lock ? " LOCK IN SHARE MODE" : ""
        return try await (db as! any SQLDatabase).raw("""
            SELECT id_activity_type, met, is_archived FROM activity_type WHERE id_activity_type = \(bind: typeID)\(lockClause)
            """).first().map(typeRow)
    }

    /// RG29 : type du référentiel (404 s'il n'existe pas), non archivé (409). Appelée avant d'écrire une séance :
    /// la ligne est verrouillée en partage jusqu'à la fin de la transaction. Une suppression simultanée du type par le
    /// back-office attend, puis voit la séance et archive ; ou bien elle passe avant, et la séance reçoit 404, pas 500.
    private static func usableType(_ typeID: UUID, on db: any Database) async throws -> TypeRow {
        guard let type = try await activityType(typeID, lock: true, on: db) else { throw ActivitiesError.typeNotFound }
        guard !type.isArchived else { throw ActivitiesError.typeArchived }
        return type
    }

    /// Séance de l'utilisateur, non ignorée ; sinon 404 (RG09, RG33)
    private static func ownActivity(_ activityID: UUID, userID: UUID, lock: Bool, on db: any Database) async throws -> Activity {
        if lock {
            _ = try await (db as! any SQLDatabase).raw("""
                SELECT id_activity FROM activity WHERE id_activity = \(bind: activityID) AND id_user = \(bind: userID) FOR UPDATE
                """).first()
        }
        guard let activity = try await Activity.query(on: db)
            .filter(\.$id == activityID)
            .filter(\.$userID == userID)
            .filter(\.$isIgnored == false)
            .first() else { throw ActivitiesError.notFound }
        return activity
    }

    private static let columns: SQLQueryString = """
        a.id_activity, a.performed_at, a.performed_on, a.duration_min, a.kcal, a.kcal_status, a.source, a.health_uuid,
        a.created_at, a.updated_at, a.id_activity_type, t.name_fr AS type_name_fr, t.name_en AS type_name_en,
        t.id_activity_category, c.code AS category_code
        """

    private static let joins: SQLQueryString = """
        FROM activity a
        JOIN activity_type t ON t.id_activity_type = a.id_activity_type
        JOIN activity_category c ON c.id_activity_category = t.id_activity_category
        """

    private static func response(activityID: UUID, userID: UUID, on db: any Database) async throws -> ActivityResponseDTO {
        guard let row = try await (db as! any SQLDatabase).raw("""
            SELECT \(columns) \(joins)
            WHERE a.id_activity = \(bind: activityID) AND a.id_user = \(bind: userID) AND a.is_ignored = FALSE
            """).first() else { throw ActivitiesError.notFound }
        return try response(row)
    }

    private static func response(_ row: any SQLRow) throws -> ActivityResponseDTO {
        ActivityResponseDTO(
            id: try row.decode(column: "id_activity", as: UUID.self),
            performedAt: try row.decode(column: "performed_at", as: Date.self),
            performedOn: try row.decode(column: "performed_on", as: LocalDate.self),
            durationMin: try row.decode(column: "duration_min", as: Int.self),
            kcal: try row.decode(column: "kcal", as: Decimal?.self),
            kcalStatus: try row.decode(column: "kcal_status", as: KcalStatus.self),
            source: try row.decode(column: "source", as: DataSource.self),
            healthUUID: try row.decode(column: "health_uuid", as: UUID?.self),
            activityTypeID: try row.decode(column: "id_activity_type", as: UUID.self),
            activityTypeNameFr: try row.decode(column: "type_name_fr", as: String.self),
            activityTypeNameEn: try row.decode(column: "type_name_en", as: String.self),
            activityCategoryID: try row.decode(column: "id_activity_category", as: UUID.self),
            activityCategoryCode: try row.decode(column: "category_code", as: String.self),
            createdAt: try row.decode(column: "created_at", as: Date.self),
            updatedAt: try row.decode(column: "updated_at", as: Date.self))
    }
}
