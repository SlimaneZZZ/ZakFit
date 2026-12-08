import HealthKit
import Testing
@testable import ZakFit

struct HealthWorkoutTypeNameTests {
    @Test func namesAreSwiftCaseNames() {
        #expect(HealthWorkoutTypeName.name(for: .running) == "running")
        #expect(HealthWorkoutTypeName.name(for: .golf) == "golf")
        #expect(HealthWorkoutTypeName.name(for: .traditionalStrengthTraining) == "traditionalStrengthTraining")
        #expect(HealthWorkoutTypeName.name(for: .highIntensityIntervalTraining) == "highIntensityIntervalTraining")
    }

    // Les 20 noms de la table de l'API (décision Q1) existent tous dans la table de l'app.
    @Test func everyMappedAPINameIsProducedByTheApp() {
        let appNames = Set(HKWorkoutActivityType.allKnownForTests.map(HealthWorkoutTypeName.name(for:)))
        for name in FakeHealthImportRepository.mappedWorkoutTypes {
            #expect(appNames.contains(name), "\(name) absent de HealthWorkoutTypeName")
        }
    }

    @Test func unknownRawValueFallsBackToUnknown() throws {
        let type = try #require(HKWorkoutActivityType(rawValue: 9_999))
        #expect(HealthWorkoutTypeName.name(for: type) == HealthWorkoutTypeName.unknown)
    }

    // Écriture : code Compendium → type Santé, `.other` sinon.
    @Test func compendiumCodesMapBackToHealthTypes() {
        #expect(HealthWorkoutTypeName.activityType(forCompendiumCode: "12050") == .running)
        #expect(HealthWorkoutTypeName.activityType(forCompendiumCode: "12070") == .running)
        #expect(HealthWorkoutTypeName.activityType(forCompendiumCode: "17190") == .walking)
        #expect(HealthWorkoutTypeName.activityType(forCompendiumCode: "02054") == .traditionalStrengthTraining)
        #expect(HealthWorkoutTypeName.activityType(forCompendiumCode: "03025") == .socialDance)
        #expect(HealthWorkoutTypeName.activityType(forCompendiumCode: "99999") == .other)
    }

    // Une séance écrite puis relue garde un nom reconnu par l'API, sauf `.other`.
    @Test func writtenTypesAreRecognisedByTheAPI() {
        for type in Set(HealthWorkoutTypeName.compendiumToHealth.values) {
            #expect(FakeHealthImportRepository.mappedWorkoutTypes.contains(HealthWorkoutTypeName.name(for: type)))
        }
    }
}

private extension HKWorkoutActivityType {
    // Valeurs brutes 1 à 100 : couvre tous les cas connus (les inconnus donnent nil).
    static var allKnownForTests: [HKWorkoutActivityType] {
        (1...100).compactMap { HKWorkoutActivityType(rawValue: $0) } + [.other]
    }
}
