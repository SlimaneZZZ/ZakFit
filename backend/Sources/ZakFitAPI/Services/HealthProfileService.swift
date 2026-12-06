import Fluent
import Foundation
import SQLKit

/// Lecture et mise à jour du profil de santé (RG10, RG12 à RG17), seulement avec un consentement actif
enum HealthProfileService {
    static func show(user: User, now: Date, on database: any Database) async throws -> HealthProfileResponseDTO {
        try await database.transaction { db in
            let profile = try await requireProfile(user: user, now: now, on: db)
            return try await response(profile, user: user, now: now, on: db)
        }
    }

    static func update(_ dto: UpdateHealthProfileDTO, user: User, now: Date,
                       on database: any Database) async throws -> HealthProfileResponseDTO {
        guard !dto.isEmpty else { throw HealthError.emptyUpdate }
        return try await database.transaction { db in
            let profile = try await requireProfile(user: user, now: now, on: db)

            // RG16 : passer végétarien à vrai efface la préférence de viande ; l'envoyer avec une préférence est refusé
            if dto.isVegetarian == true, case .value = dto.meatPreference {
                throw HealthError.vegetarianWithMeatPreference
            }

            // État final, puis contrôles
            let birthYear = dto.birthYear.applied(to: profile.birthYear)
            let heightCm = dto.heightCm.applied(to: profile.heightCm)
            let isVegetarian = dto.isVegetarian ?? profile.isVegetarian
            let isVegan = dto.isVegan ?? profile.isVegan
            var meatPreference = dto.meatPreference.applied(to: profile.meatPreference)
            if dto.isVegetarian == true { meatPreference = nil }

            if let birthYear {
                guard birthYear >= 1900 else { throw HealthError.invalidBirthYear }
                guard LocalDate(now, in: user.zone).year - birthYear >= 18 else { throw HealthError.underage }
            }
            if let heightCm, !(100...250).contains(heightCm) { throw HealthError.invalidHeight }
            if isVegan && !isVegetarian { throw HealthError.veganRequiresVegetarian }
            if isVegetarian && meatPreference != nil { throw HealthError.vegetarianWithMeatPreference }

            profile.birthYear = birthYear
            profile.sex = dto.sex.applied(to: profile.sex)
            profile.heightCm = heightCm
            profile.activityLevel = dto.activityLevel.applied(to: profile.activityLevel)
            profile.goalOrientation = dto.goalOrientation.applied(to: profile.goalOrientation)
            profile.meatPreference = meatPreference
            profile.isVegetarian = isVegetarian
            profile.isVegan = isVegan
            profile.updatedAt = now
            try await profile.save(on: db)

            if let ids = dto.allergenIDs {
                try await replaceAllergens(ids, profileID: try profile.requireID(), on: db as! any SQLDatabase)
            }
            // RG34, RG52 : objectif recalculé et versionné en mode calculé, sous le verrou pris par requireProfile
            try await GoalService.recompute(user: user, now: now, on: db)
            return try await response(profile, user: user, now: now, on: db)
        }
    }

    /// RG17 : la liste envoyée remplace toute la liste
    private static func replaceAllergens(_ ids: [UUID], profileID: UUID, on sql: any SQLDatabase) async throws {
        guard Set(ids).count == ids.count else { throw HealthError.duplicateAllergen }
        guard ids.count <= 14 else { throw HealthError.tooManyAllergens }
        if !ids.isEmpty {
            let known = try await sql.raw("""
                SELECT COUNT(*) AS n FROM allergen WHERE id_allergen IN (\(binds: ids))
                """).first()?.decode(column: "n", as: Int.self) ?? 0
            guard known == ids.count else { throw HealthError.unknownAllergen }
        }
        try await sql.raw("DELETE FROM health_profile_allergen WHERE id_health_profile = \(bind: profileID)").run()
        for id in ids {
            try await sql.raw("""
                INSERT INTO health_profile_allergen (id_health_profile, id_allergen) VALUES (\(bind: profileID), \(bind: id))
                """).run()
        }
    }

    /// 409 sans consentement actif. Le profil est créé avec le consentement ; s'il manque, on le recrée vide.
    /// Appelé dans une transaction : le compte reste verrouillé jusqu'à la fin, si bien qu'un retrait
    /// simultané attend, et que deux lectures simultanées ne créent pas deux profils.
    private static func requireProfile(user: User, now: Date, on db: any Database) async throws -> HealthProfile {
        let userID = try user.requireID()
        try await ConsentService.lockAccount(userID: userID, on: db)
        guard try await ConsentService.activeConsent(userID: userID, on: db) != nil else {
            throw HealthError.consentRequired
        }
        if let profile = try await HealthProfile.query(on: db).filter(\.$userID == userID).first() {
            return profile
        }
        let profile = HealthProfile(userID: userID, now: now)
        try await profile.create(on: db)
        return profile
    }

    private static func response(_ profile: HealthProfile, user: User, now: Date,
                                 on db: any Database) async throws -> HealthProfileResponseDTO {
        let sql = db as! any SQLDatabase
        let profileID = try profile.requireID()
        let userID = try user.requireID()
        let allergens = try await sql.raw("""
            SELECT a.id_allergen, a.code, a.name_fr, a.name_en
            FROM health_profile_allergen h JOIN allergen a ON a.id_allergen = h.id_allergen
            WHERE h.id_health_profile = \(bind: profileID) ORDER BY a.code
            """).all().map {
                AllergenResponseDTO(id: try $0.decode(column: "id_allergen", as: UUID.self),
                                    code: try $0.decode(column: "code", as: String.self),
                                    nameFr: try $0.decode(column: "name_fr", as: String.self),
                                    nameEn: try $0.decode(column: "name_en", as: String.self))
            }
        // RG39 : le poids courant est celui de la dernière pesée, il n'est pas stocké à part
        let lastWeighIn = try await sql.raw("""
            SELECT weight_kg, weighed_on FROM weigh_in
            WHERE id_user = \(bind: userID) AND is_ignored = FALSE
            ORDER BY weighed_on DESC LIMIT 1
            """).first()
        let weight = try lastWeighIn?.decode(column: "weight_kg", as: Double.self)
        let weighedOn = try lastWeighIn?.decode(column: "weighed_on", as: LocalDate.self)

        let isComplete = profile.birthYear != nil && profile.sex != nil && profile.heightCm != nil
            && profile.activityLevel != nil && profile.goalOrientation != nil && weight != nil
        var ageOutside = false
        if let birthYear = profile.birthYear {
            let age = LocalDate(now, in: user.zone).year - birthYear
            ageOutside = age < 19 || age > 78
        }
        return HealthProfileResponseDTO(
            id: profileID, birthYear: profile.birthYear, sex: profile.sex, heightCm: profile.heightCm,
            activityLevel: profile.activityLevel, goalOrientation: profile.goalOrientation,
            meatPreference: profile.meatPreference, isVegetarian: profile.isVegetarian, isVegan: profile.isVegan,
            allergens: allergens, currentWeightKg: weight, currentWeightOn: weighedOn,
            isComplete: isComplete, ageOutsideFormulaRange: ageOutside, updatedAt: profile.updatedAt
        )
    }
}
