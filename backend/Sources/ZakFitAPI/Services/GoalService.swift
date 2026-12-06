import Fluent
import Foundation
import SQLKit

/// Objectif calorique et ses versions (RG34 à RG36, RG52). Toute écriture se fait sous le verrou du compte
/// (ConsentService.lockAccount) : un retrait du consentement simultané (RG11) attend, et ne laisse derrière lui
/// ni version calculée ni objectif calculé à partir d'un poids effacé.
enum GoalService {
    // MARK: - Lecture

    /// UC20 : 404 tant qu'aucun objectif n'est défini
    static func show(user: User, now: Date, on db: any Database) async throws -> CalorieGoalResponseDTO {
        guard let goal = try await goal(userID: try user.requireID(), on: db) else { throw GoalsError.notFound }
        return try await response(goal, user: user, now: now, on: db)
    }

    /// UC20, UC24, RG52 : versions de la plus récente à la plus ancienne. Avec une plage, celles qui s'appliquent
    /// au moins un jour de la plage, y compris celle qui court déjà au premier jour (hypothèse H20).
    /// Décision 4 (repli, relecture du 04/12, M5) : les jours de la plage antérieurs à toute version, mais pas à la
    /// création du compte, prennent la plus ancienne version ; elle est alors comprise. Avant la création, rien.
    static func history(user: User, from: LocalDate?, to: LocalDate?, on db: any Database) async throws -> [CalorieTargetVersionDTO] {
        guard let goal = try await goal(userID: try user.requireID(), on: db) else { return [] }
        let versions = try await versions(goalID: try goal.requireID(), on: db)
        var kept: [CalorieTargetVersionDTO] = []
        for (index, version) in versions.enumerated() {
            // Une version vaut de effectiveFrom jusqu'à la veille de la suivante
            let lastDay = index + 1 < versions.count ? versions[index + 1].effectiveFrom.adding(days: -1) : nil
            if let to, version.effectiveFrom > to { continue }
            if let from, let lastDay, lastDay < from { continue }
            kept.append(version)
        }
        if let oldest = versions.first, kept.first?.id != oldest.id {
            // Premier jour de la plage qui peut avoir une cible
            let firstDay = max(from ?? accountStart(user), accountStart(user))
            if firstDay < oldest.effectiveFrom, to.map({ firstDay <= $0 }) ?? true {
                kept.insert(oldest, at: 0)
            }
        }
        return kept.reversed()
    }

    /// RG52 et décisions du 02/12 et du 04/12 : version qui s'applique au jour donné. Un jour antérieur à toute
    /// version prend la plus ancienne version restante, mais seulement à partir du jour local de création du compte ;
    /// avant, il n'y a pas de cible.
    static func target(for user: User, on day: LocalDate, on db: any Database) async throws -> CalorieTargetVersionDTO? {
        try await target(userID: try user.requireID(), accountStart: accountStart(user), day: day, on: db)
    }

    static func target(userID: UUID, accountStart: LocalDate, day: LocalDate, on db: any Database) async throws -> CalorieTargetVersionDTO? {
        guard day >= accountStart, let goal = try await goal(userID: userID, on: db) else { return nil }
        let goalID = try goal.requireID()
        let applying = try await CalorieTargetHistory.query(on: db)
            .filter(\.$calorieGoalID == goalID)
            .filter(\.$effectiveFrom <= day)
            .sort(\.$effectiveFrom, .descending)
            .first()
        if let applying { return try versionDTO(applying) }
        return try await CalorieTargetHistory.query(on: db)
            .filter(\.$calorieGoalID == goalID)
            .sort(\.$effectiveFrom, .ascending)
            .first()
            .map(versionDTO)
    }

    /// Jour local de création du compte, dans le fuseau actuel du profil
    static func accountStart(_ user: User) -> LocalDate {
        LocalDate(user.createdAt, in: user.zone)
    }

    /// Colonnes d'une version lisibles par `targetSQL`, en liste fermée
    enum TargetColumn: String, Sendable {
        case kcal = "kcal_target"
        case protein = "protein_g_target"
        case carbs = "carbs_g_target"
        case fat = "fat_g_target"
    }

    /// La même règle que `target(userID:accountStart:day:)`, en sous-requête pour le SQL écrit à la main
    /// (tableau de bord, historique, statistiques).
    /// - `goalID` : expression de l'identifiant de l'objectif, par exemple `g.id_calorie_goal` ;
    /// - `day` : expression d'un jour, colonne ou paramètre lié ;
    /// - `accountStart` : expression du premier jour local du compte (calculé en Swift, puis lié).
    static func targetSQL(_ column: TargetColumn, goalID: SQLQueryString, day: SQLQueryString,
                          accountStart: SQLQueryString) -> SQLQueryString {
        let name = SQLQueryString(column.rawValue)
        return """
            (CASE WHEN \(day) < \(accountStart) THEN NULL ELSE COALESCE(
              (SELECT cth.\(name) FROM calorie_target_history cth
               WHERE cth.id_calorie_goal = \(goalID) AND cth.effective_from <= \(day)
               ORDER BY cth.effective_from DESC LIMIT 1),
              (SELECT cth.\(name) FROM calorie_target_history cth
               WHERE cth.id_calorie_goal = \(goalID)
               ORDER BY cth.effective_from ASC LIMIT 1)) END)
            """
    }

    // MARK: - Écriture

    /// UC20, RG34 à RG36, RG52. Crée l'objectif à la fin du questionnaire, puis le modifie.
    /// Une version datée du jour local est enregistrée si la cible, les macros ou le mode changent (C4 amendé le 04/12).
    static func save(_ dto: SaveCalorieGoalDTO, user: User, now: Date, on database: any Database) async throws -> CalorieGoalResponseDTO {
        // Contrôles du corps, sur les valeurs reçues
        switch dto.mode {
        case .manual:
            guard let kcal = dto.manualKcal else { throw GoalsError.manualKcalRequired }
            guard (EnergyCalculator.minimumKcal...EnergyCalculator.maximumKcal).contains(kcal) else { throw GoalsError.invalidManualKcal }
        case .computed:
            guard dto.manualKcal == nil else { throw GoalsError.manualKcalWithComputed }
        }
        let customMacros = try checkedCustomMacros(dto)

        let userID = try user.requireID()
        let today = LocalDate(now, in: user.zone)
        return try await database.transaction { db in
            try await ConsentService.lockAccount(userID: userID, on: db)
            let targetKcal: Int
            switch dto.mode {
            case .manual:
                targetKcal = dto.manualKcal!
            case .computed:
                // Consentement, profil complet et au moins une pesée : 409 sinon
                let inputs = try await healthInputs(userID: userID, on: db)
                guard inputs.consent else { throw HealthError.consentRequired }
                guard inputs.profileIsComplete else { throw GoalsError.incompleteProfile }
                guard let computation = inputs.computation(year: today.year) else { throw GoalsError.noWeighIn }
                targetKcal = computation.targetKcal
            }
            let macros = customMacros ?? EnergyCalculator.defaultMacros(kcal: targetKcal)

            let goal = try await goal(userID: userID, on: db) ?? CalorieGoal(userID: userID, now: now)
            goal.mode = dto.mode
            goal.manualKcal = dto.mode == .manual ? targetKcal : nil
            goal.macrosCustom = dto.macrosCustom
            set(macros, on: goal)
            goal.updatedAt = now
            try await goal.save(on: db)
            try await recordVersion(goalID: try goal.requireID(), kcal: targetKcal, macros: macros,
                                    mode: dto.mode, day: today, on: db)
            return try await response(goal, user: user, now: now, on: db)
        }
    }

    /// RG36 : les trois grammes sont obligatoires avec des macros personnalisées, de 0 à 1 000 g
    private static func checkedCustomMacros(_ dto: SaveCalorieGoalDTO) throws -> EnergyCalculator.Macros? {
        guard dto.macrosCustom else { return nil }
        guard let protein = dto.proteinGTarget, let carbs = dto.carbsGTarget, let fat = dto.fatGTarget else {
            throw GoalsError.macrosRequired
        }
        guard [protein, carbs, fat].allSatisfy({ (0...1000).contains($0) }) else { throw GoalsError.invalidMacro }
        return .init(protein: protein, carbs: carbs, fat: fat)
    }

    /// RG34, RG52 : recalcul de l'objectif calculé après un changement du profil de santé ou du poids.
    /// Appelé dans la transaction de l'appelant, qui a déjà verrouillé le compte. La version est datée du jour
    /// local courant, même pour une pesée d'un jour passé : les bilans passés restent figés (décision du 04/12).
    /// Si le calcul n'est plus possible (dernière pesée supprimée, champ du profil vidé), rien ne change :
    /// la cible reste la dernière version, et le calcul reprend à la prochaine donnée complète (décision du 04/12).
    static func recompute(user: User, now: Date, on db: any Database) async throws {
        let userID = try user.requireID()
        guard let goal = try await goal(userID: userID, on: db), goal.mode == .computed else { return }
        let today = LocalDate(now, in: user.zone)
        guard let computation = try await healthInputs(userID: userID, on: db).computation(year: today.year) else { return }
        let macros = goal.macrosCustom ? storedMacros(goal) : EnergyCalculator.defaultMacros(kcal: computation.targetKcal)
        if macros != storedMacros(goal) {
            set(macros, on: goal)
            goal.updatedAt = now
            try await goal.save(on: db)
        }
        try await recordVersion(goalID: try goal.requireID(), kcal: computation.targetKcal, macros: macros,
                                mode: .computed, day: today, on: db)
    }

    /// RG52 : une version datée de `day` si la cible, les macros ou le mode diffèrent de la dernière version.
    /// Le mode compte même à cible égale (amendement C4) : sinon un retrait du consentement, qui efface les versions
    /// calculées, pourrait laisser le jour sans cible, ou garder une version saisie après le retour au mode calculé.
    /// Une version du même jour est remplacée (une version par jour au plus, `uq_calorie_target_history_day`).
    private static func recordVersion(goalID: UUID, kcal: Int, macros: EnergyCalculator.Macros, mode: CalorieGoalMode,
                                      day: LocalDate, on db: any Database) async throws {
        if let last = try await CalorieTargetHistory.query(on: db)
            .filter(\.$calorieGoalID == goalID)
            .sort(\.$effectiveFrom, .descending)
            .first(),
           last.kcalTarget == kcal, last.mode == mode,
           last.proteinGTarget == macros.protein, last.carbsGTarget == macros.carbs, last.fatGTarget == macros.fat {
            return
        }
        try await (db as! any SQLDatabase).raw("""
            INSERT INTO calorie_target_history
              (id_calorie_target_history, effective_from, kcal_target, protein_g_target, carbs_g_target, fat_g_target, mode, id_calorie_goal)
            VALUES (\(bind: UUID()), \(bind: day), \(bind: kcal), \(bind: macros.protein), \(bind: macros.carbs),
                    \(bind: macros.fat), \(bind: mode.rawValue), \(bind: goalID))
            ON DUPLICATE KEY UPDATE kcal_target = VALUES(kcal_target), protein_g_target = VALUES(protein_g_target),
              carbs_g_target = VALUES(carbs_g_target), fat_g_target = VALUES(fat_g_target), mode = VALUES(mode)
            """).run()
    }

    // MARK: - Données de santé du calcul

    /// Profil de santé et poids courant, lus seulement avec un consentement actif (RG10)
    private struct HealthInputs {
        let consent: Bool
        let profile: HealthProfile?
        let weightKg: Decimal?

        var profileIsComplete: Bool {
            guard let profile else { return false }
            return profile.birthYear != nil && profile.sex != nil && profile.heightCm != nil
                && profile.activityLevel != nil && profile.goalOrientation != nil
        }

        /// Âge RG12 : année en cours moins année de naissance
        func age(year: Int) -> Int? {
            profile?.birthYear.map { year - $0 }
        }

        /// Ce que demande la dépense de repos (§1) : sexe, âge, taille et poids
        func person(year: Int) -> EnergyCalculator.Person? {
            guard let sex = profile?.sex, let age = age(year: year), let height = profile?.heightCm, let weightKg else { return nil }
            return .init(sex: sex, weightKg: weightKg, heightCm: height, age: age)
        }

        /// Objectif calculé (§1 à §3), ou nil s'il manque une donnée
        func computation(year: Int) -> EnergyCalculator.Computation? {
            guard let person = person(year: year), let level = profile?.activityLevel,
                  let orientation = profile?.goalOrientation else { return nil }
            return EnergyCalculator.computedGoal(person, level: level, orientation: orientation)
        }
    }

    private static func healthInputs(userID: UUID, on db: any Database) async throws -> HealthInputs {
        guard try await ConsentService.activeConsent(userID: userID, on: db) != nil else {
            return HealthInputs(consent: false, profile: nil, weightKg: nil)
        }
        let profile = try await HealthProfile.query(on: db).filter(\.$userID == userID).first()
        let weight = try await WeighInService.currentWeight(userID: userID, on: db)
        return HealthInputs(consent: true, profile: profile, weightKg: weight)
    }

    // MARK: - Outils

    private static func goal(userID: UUID, on db: any Database) async throws -> CalorieGoal? {
        try await CalorieGoal.query(on: db).filter(\.$userID == userID).first()
    }

    /// Versions de la plus ancienne à la plus récente
    private static func versions(goalID: UUID, on db: any Database) async throws -> [CalorieTargetVersionDTO] {
        try await CalorieTargetHistory.query(on: db)
            .filter(\.$calorieGoalID == goalID)
            .sort(\.$effectiveFrom, .ascending)
            .all()
            .map(versionDTO)
    }

    private static func versionDTO(_ version: CalorieTargetHistory) throws -> CalorieTargetVersionDTO {
        CalorieTargetVersionDTO(id: try version.requireID(), effectiveFrom: version.effectiveFrom, kcalTarget: version.kcalTarget,
                                proteinGTarget: version.proteinGTarget, carbsGTarget: version.carbsGTarget,
                                fatGTarget: version.fatGTarget, mode: version.mode)
    }

    private static func storedMacros(_ goal: CalorieGoal) -> EnergyCalculator.Macros {
        .init(protein: goal.proteinGTarget, carbs: goal.carbsGTarget, fat: goal.fatGTarget)
    }

    private static func set(_ macros: EnergyCalculator.Macros, on goal: CalorieGoal) {
        goal.proteinGTarget = macros.protein
        goal.carbsGTarget = macros.carbs
        goal.fatGTarget = macros.fat
    }

    /// Cible effective, détail du calcul et avertissements (RG12, RG35, RG36). En mode calculé, la cible est
    /// recalculée à la lecture (hypothèse H9) ; si le calcul n'est plus possible, c'est la dernière version.
    private static func response(_ goal: CalorieGoal, user: User, now: Date, on db: any Database) async throws -> CalorieGoalResponseDTO {
        let userID = try user.requireID()
        let year = LocalDate(now, in: user.zone).year
        let inputs = try await healthInputs(userID: userID, on: db)
        var computation: EnergyCalculator.Computation?
        var macros = storedMacros(goal)
        let effectiveKcal: Int
        switch goal.mode {
        case .manual:
            // ck_calorie_goal_mode garantit la valeur en mode saisi
            effectiveKcal = goal.manualKcal ?? EnergyCalculator.minimumKcal
        case .computed:
            if let live = inputs.computation(year: year) {
                computation = live
                effectiveKcal = live.targetKcal
                if !goal.macrosCustom { macros = EnergyCalculator.defaultMacros(kcal: live.targetKcal) }
            } else {
                let last = try await CalorieTargetHistory.query(on: db)
                    .filter(\.$calorieGoalID == goal.requireID())
                    .sort(\.$effectiveFrom, .descending)
                    .first()
                effectiveKcal = last?.kcalTarget
                    ?? min(max(EnergyCalculator.energy(of: macros), EnergyCalculator.minimumKcal), EnergyCalculator.maximumKcal)
            }
        }

        var warnings: [CalorieGoalWarning] = []
        if goal.mode == .manual, let person = inputs.person(year: year), effectiveKcal < EnergyCalculator.restingKcal(person) {
            warnings.append(.belowRestingEnergy)
        }
        if goal.macrosCustom {
            if EnergyCalculator.macrosEnergyMismatch(macros, kcal: effectiveKcal) { warnings.append(.macrosEnergyMismatch) }
            if EnergyCalculator.macrosOutsideANSES(macros) { warnings.append(.macrosOutsideANSES) }
        }
        if let age = inputs.age(year: year), !EnergyCalculator.formulaAges.contains(age) {
            warnings.append(.ageOutsideFormulaRange)
        }

        return CalorieGoalResponseDTO(
            id: try goal.requireID(), mode: goal.mode, manualKcal: goal.manualKcal, effectiveKcal: effectiveKcal,
            computation: computation.map {
                .init(restingKcal: $0.restingKcal, pal: $0.pal, totalKcal: $0.totalKcal,
                      orientationAdjustmentKcal: $0.orientationAdjustmentKcal,
                      floorApplied: $0.floorApplied, ceilingApplied: $0.ceilingApplied)
            },
            proteinGTarget: macros.protein, carbsGTarget: macros.carbs, fatGTarget: macros.fat,
            macrosCustom: goal.macrosCustom, warnings: warnings, updatedAt: goal.updatedAt)
    }
}
