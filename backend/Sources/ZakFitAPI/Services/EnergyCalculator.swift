import Foundation

/// Calculs d'énergie de 02-formules.md (§1 à §4, §6, §8), sans base ni horloge. Tout se calcule en Decimal ;
/// les arrondis sont ceux du document et du générateur de la démo (0,5 vers le haut, dizaine supérieure).
enum EnergyCalculator {
    /// RG12 : plage d'âge de l'équation de Mifflin-St Jeor (498 adultes de 19 à 78 ans)
    static let formulaAges: ClosedRange<Int> = 19...78
    /// RG34, RG35 : bornes de la cible, calculée ou saisie
    static let minimumKcal = 1200
    static let maximumKcal = 6000

    /// Ce que demande la formule : le profil de santé complet et le poids de la dernière pesée
    struct Person: Sendable {
        let sex: Sex
        let weightKg: Decimal
        let heightCm: Int
        let age: Int
    }

    /// Détail du calcul (schéma CalorieGoalComputation), avec la cible obtenue
    struct Computation: Sendable, Equatable {
        let restingKcal: Int
        let pal: Decimal
        let totalKcal: Int
        let orientationAdjustmentKcal: Int
        let floorApplied: Bool
        let ceilingApplied: Bool
        let targetKcal: Int
    }

    /// Objectifs de macros en grammes
    struct Macros: Sendable, Equatable {
        let protein: Int
        let carbs: Int
        let fat: Int
    }

    // MARK: - Objectif calorique (§1 à §3)

    /// §1 : Mifflin-St Jeor, arrondie à l'unité
    static func restingKcal(_ person: Person) -> Int {
        let base = 10 * person.weightKg + Decimal(string: "6.25")! * Decimal(person.heightCm) - 5 * Decimal(person.age)
        return integer(base + (person.sex == .male ? 5 : -161))
    }

    /// §2 : PAL de l'EFSA
    static func pal(_ level: ActivityLevel) -> Decimal {
        switch level {
        case .low: Decimal(string: "1.4")!
        case .moderate: Decimal(string: "1.6")!
        case .active: Decimal(string: "1.8")!
        case .veryActive: Decimal(string: "2.0")!
        }
    }

    /// §3 : −500, 0 ou +300 kcal selon l'orientation (RG15)
    static func orientationAdjustment(_ orientation: GoalOrientation) -> Int {
        switch orientation {
        case .lose: -500
        case .maintain: 0
        case .gain: 300
        }
    }

    static func computedGoal(_ person: Person, level: ActivityLevel, orientation: GoalOrientation) -> Computation {
        computedGoal(restingKcal: restingKcal(person), level: level, orientation: orientation)
    }

    /// §3 : Objectif = min(6 000, dizaine supérieure de max(REE × PAL + ajustement, REE, 1 200)).
    /// La REE arrondie sert au calcul, comme dans le générateur de la démo.
    static func computedGoal(restingKcal: Int, level: ActivityLevel, orientation: GoalOrientation) -> Computation {
        let pal = pal(level)
        let total = Decimal(restingKcal) * pal
        let adjustment = orientationAdjustment(orientation)
        let adjusted = total + Decimal(adjustment)
        let floor = Decimal(max(restingKcal, minimumKcal))
        let floorApplied = adjusted < floor
        let base = max(adjusted, floor)
        let rounded = tensAbove(base)
        let ceilingApplied = rounded > maximumKcal
        return Computation(restingKcal: restingKcal, pal: pal, totalKcal: integer(total),
                           orientationAdjustmentKcal: adjustment, floorApplied: floorApplied,
                           ceilingApplied: ceilingApplied, targetKcal: min(rounded, maximumKcal))
    }

    // MARK: - Macros (§4, RG36)

    /// 15 % de protéines, 48 % de glucides, 37 % de lipides, à 4, 4 et 9 kcal par gramme
    static func defaultMacros(kcal: Int) -> Macros {
        let k = Decimal(kcal)
        return Macros(protein: integer(k * Decimal(string: "0.15")! / 4),
                      carbs: integer(k * Decimal(string: "0.48")! / 4),
                      fat: integer(k * Decimal(string: "0.37")! / 9))
    }

    /// 4 P + 4 G + 9 L
    static func energy(of macros: Macros) -> Int {
        4 * macros.protein + 4 * macros.carbs + 9 * macros.fat
    }

    /// RG36 : écart de plus de 10 % entre l'énergie des macros et la cible
    static func macrosEnergyMismatch(_ macros: Macros, kcal: Int) -> Bool {
        Decimal(abs(energy(of: macros) - kcal)) > Decimal(kcal) / 10
    }

    /// Répartition hors des intervalles de l'ANSES (P 10-20 %, G 40-55 %, L 35-40 %), bornes incluses.
    /// Les parts se calculent sur l'énergie des macros elles-mêmes (hypothèse H11 de la recherche du 04/12).
    static func macrosOutsideANSES(_ macros: Macros) -> Bool {
        let total = Decimal(energy(of: macros))
        guard total > 0 else { return true }
        func share(_ kcal: Int) -> Decimal { Decimal(kcal) * 100 / total }
        func within(_ kcal: Int, _ low: Decimal, _ high: Decimal) -> Bool { (low...high).contains(share(kcal)) }
        return !(within(4 * macros.protein, 10, 20) && within(4 * macros.carbs, 40, 55) && within(9 * macros.fat, 35, 40))
    }

    // MARK: - Activité (§6, §8)

    /// §6 : (MET − 1) × poids × durée en heures, sans arrondi
    static func netKcal(met: Decimal, weightKg: Decimal, minutes: Decimal) -> Decimal {
        (met - 1) * weightKg * minutes / 60
    }

    /// §8 : minutes = kcal manquantes / ((MET − 1) × poids) × 60, arrondies à la minute supérieure pour
    /// atteindre l'objectif (hypothèse H10). Nil si rien ne manque ou si l'activité ne brûle rien au-delà du repos.
    static func suggestionMinutes(missingKcal: Decimal, met: Decimal, weightKg: Decimal) -> Int? {
        guard missingKcal > 0, met > 1, weightKg > 0 else { return nil }
        var minutes = missingKcal / ((met - 1) * weightKg) * 60
        var result = Decimal()
        NSDecimalRound(&result, &minutes, 0, .up)
        return NSDecimalNumber(decimal: result).intValue
    }

    // MARK: - Arrondis

    /// Au plus proche, 0,5 vers le haut (valeurs positives)
    static func integer(_ value: Decimal) -> Int {
        NSDecimalNumber(decimal: value.rounded(scale: 0)).intValue
    }

    /// Dizaine supérieure : 2 434,4 donne 2 440, 2 420 reste 2 420
    static func tensAbove(_ value: Decimal) -> Int {
        var tens = value / 10
        var result = Decimal()
        NSDecimalRound(&result, &tens, 0, .up)
        return NSDecimalNumber(decimal: result).intValue * 10
    }
}
