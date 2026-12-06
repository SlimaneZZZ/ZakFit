import Foundation
import Testing
@testable import ZakFitAPI

// Oracles de la recherche du 04/12 (§7) et de 02-formules.md, sans base
@Suite("Calculs d'énergie et dates, sans base")
struct EnergyCalculatorTests {
    func dec(_ text: String) -> Decimal { Decimal(string: text)! }

    /// Zak : homme, né en 1994 (32 ans en 2026), 180 cm, modérément actif, perte
    func zak(_ kg: String) -> EnergyCalculator.Computation {
        EnergyCalculator.computedGoal(.init(sex: .male, weightKg: dec(kg), heightCm: 180, age: 32),
                                      level: .moderate, orientation: .lose)
    }

    @Test("Objectif calculé de Zak : REE, dizaine supérieure et macros 15/48/37 de la démo")
    func zakOracles() {
        let first = zak("86.40")
        #expect(first.restingKcal == 1834 && first.targetKcal == 2440)
        #expect(first.pal == dec("1.6") && first.totalKcal == 2934 && first.orientationAdjustmentKcal == -500)
        #expect(!first.floorApplied && !first.ceilingApplied)
        // 91,5 g de protéines : 0,5 vers le haut
        #expect(EnergyCalculator.defaultMacros(kcal: 2440) == .init(protein: 92, carbs: 293, fat: 100))

        let expected: [(String, Int, Int)] = [("86.10", 1831, 2430), ("85.90", 1829, 2430), ("85.50", 1825, 2420),
                                              ("84.70", 1817, 2410), ("83.90", 1809, 2400), ("83.60", 1806, 2390)]
        for (kg, ree, target) in expected {
            let result = zak(kg)
            #expect(result.restingKcal == ree && result.targetKcal == target, "\(kg) kg")
        }
        #expect(EnergyCalculator.defaultMacros(kcal: 2430) == .init(protein: 91, carbs: 292, fat: 100))
        // 2 420,0 est déjà une dizaine : il reste 2 420
        #expect(EnergyCalculator.defaultMacros(kcal: 2420) == .init(protein: 91, carbs: 290, fat: 99))
        // Exemple de l'OpenAPI : REE 1 650, PAL 1,6, maintien
        let example = EnergyCalculator.computedGoal(restingKcal: 1650, level: .moderate, orientation: .maintain)
        #expect(example.targetKcal == 2640 && example.totalKcal == 2640 && example.orientationAdjustmentKcal == 0)
        #expect(EnergyCalculator.defaultMacros(kcal: 2640) == .init(protein: 99, carbs: 317, fat: 109))
    }

    @Test("Plancher de la dépense de repos, plancher de 1 200 kcal et plafond de 6 000 kcal")
    func floorsAndCeiling() {
        // Femme, 55 kg, 160 cm, 30 ans, peu active, perte : 1 239 × 1,4 − 500 = 1 234,6 < REE
        let restFloor = EnergyCalculator.computedGoal(.init(sex: .female, weightKg: 55, heightCm: 160, age: 30),
                                                      level: .low, orientation: .lose)
        #expect(restFloor.restingKcal == 1239 && restFloor.targetKcal == 1240 && restFloor.floorApplied && !restFloor.ceilingApplied)
        // Femme, 45 kg, 152 cm, 60 ans : 939 × 1,4 − 500 = 814,6
        let fixedFloor = EnergyCalculator.computedGoal(.init(sex: .female, weightKg: 45, heightCm: 152, age: 60),
                                                       level: .low, orientation: .lose)
        #expect(fixedFloor.restingKcal == 939 && fixedFloor.targetKcal == 1200 && fixedFloor.floorApplied)
        // Homme, 300 kg, 250 cm, 19 ans, très actif, prise : REE 4 472,5 arrondie à 4 473
        let ceiling = EnergyCalculator.computedGoal(.init(sex: .male, weightKg: 300, heightCm: 250, age: 19),
                                                    level: .veryActive, orientation: .gain)
        #expect(ceiling.restingKcal == 4473 && ceiling.targetKcal == 6000 && ceiling.ceilingApplied && !ceiling.floorApplied)
        #expect(EnergyCalculator.tensAbove(dec("1214")) == 1220 && EnergyCalculator.tensAbove(dec("2420.0")) == 2420)
        #expect(EnergyCalculator.formulaAges.contains(19) && EnergyCalculator.formulaAges.contains(78))
        #expect(!EnergyCalculator.formulaAges.contains(18) && !EnergyCalculator.formulaAges.contains(79))
    }

    @Test("Macros personnalisées : écart de 10 % et intervalles de l'ANSES")
    func macroWarnings() {
        // Exemple de l'OpenAPI : 2 400 kcal, 140/260/85 → 2 365 kcal, écart 35 ; protéines 23,7 % > 20 %
        let example = EnergyCalculator.Macros(protein: 140, carbs: 260, fat: 85)
        #expect(EnergyCalculator.energy(of: example) == 2365)
        #expect(!EnergyCalculator.macrosEnergyMismatch(example, kcal: 2400))
        #expect(EnergyCalculator.macrosOutsideANSES(example))
        // Répartition par défaut : dans les intervalles, sans écart
        let standard = EnergyCalculator.defaultMacros(kcal: 2440)
        #expect(!EnergyCalculator.macrosOutsideANSES(standard) && !EnergyCalculator.macrosEnergyMismatch(standard, kcal: 2440))
        // Écart de plus de 10 % : 2 000 kcal de macros pour 2 400 (seuil 240)
        #expect(EnergyCalculator.macrosEnergyMismatch(.init(protein: 75, carbs: 240, fat: 82), kcal: 2400))
        #expect(EnergyCalculator.macrosOutsideANSES(.init(protein: 0, carbs: 0, fat: 0)))
    }

    @Test("MET net et minutes de la suggestion d'activité")
    func activitySuggestion() {
        // 75 min de course à 9,3 MET, 70 kg
        #expect(EnergyCalculator.netKcal(met: dec("9.3"), weightKg: 70, minutes: 75) == dec("726.25"))
        // Marche rapide, 200 kcal manquantes : 45,11 min, arrondies à la minute supérieure
        #expect(EnergyCalculator.suggestionMinutes(missingKcal: 200, met: dec("4.8"), weightKg: 70) == 46)
        #expect(EnergyCalculator.suggestionMinutes(missingKcal: 0, met: dec("4.8"), weightKg: 70) == nil)
        #expect(EnergyCalculator.suggestionMinutes(missingKcal: 100, met: 1, weightKg: 70) == nil)
    }

    @Test("LocalDate : ajout de jours, lundi ISO et premier du mois")
    func localDateHelpers() throws {
        let day = try #require(LocalDate("2026-12-02"))
        #expect(day.adding(days: 30).description == "2027-01-01")
        #expect(day.adding(days: -29).description == "2026-11-03")
        #expect(try #require(LocalDate("2028-02-28")).adding(days: 1).description == "2028-02-29")
        // Semaine ISO du mercredi 2/12/2026 : lundi 30/11 au dimanche 6/12
        #expect(day.isoWeekStart.description == "2026-11-30")
        #expect(try #require(LocalDate("2026-12-06")).isoWeekStart.description == "2026-11-30")
        #expect(try #require(LocalDate("2026-11-30")).isoWeekStart.description == "2026-11-30")
        #expect(try #require(LocalDate("2027-01-01")).isoWeekStart.description == "2026-12-28")
        #expect(day.monthStart.description == "2026-12-01")
        #expect(day.days(to: day.adding(days: 365)) == 365)
    }
}
