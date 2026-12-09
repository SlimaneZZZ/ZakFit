import Foundation
import HealthKit

// Accès réel à l'app Santé (HealthService pour l'écriture, HealthDataReader pour l'import).
// Lecture : séances, poids, énergie active. Écriture : séances (HKWorkoutBuilder) et pesées saisies dans ZakFit.
// Ce qui vient de ZakFit (HKSource.default()) n'est jamais relu : l'API l'écarterait aussi (skippedOwnSource).
// Les appelants ne viennent ici qu'avec le consentement santé actif (RG10).
struct HealthKitService: HealthService, HealthDataReader {
    private let store: HKHealthStore

    init(store: HKHealthStore = HKHealthStore()) {
        self.store = store
    }

    private static let workoutType = HKObjectType.workoutType()
    private static let bodyMassType = HKQuantityType(.bodyMass)
    private static let activeEnergyType = HKQuantityType(.activeEnergyBurned)

    // L'énergie active est écrite avec la séance (kcal saisies ou estimées), d'où le partage de ce type aussi.
    private static let shareTypes: Set<HKSampleType> = [workoutType, bodyMassType, activeEnergyType]
    private static let readTypes: Set<HKObjectType> = [workoutType, bodyMassType, activeEnergyType]

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: - Autorisation

    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
    }

    func authorizationState() async -> HealthAuthorizationState {
        guard isAvailable else { return .unavailable }
        let status = try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)
        guard status == .unnecessary else { return .notRequested }
        return .requested(
            canWriteWorkouts: store.authorizationStatus(for: Self.workoutType) == .sharingAuthorized,
            canWriteWeight: store.authorizationStatus(for: Self.bodyMassType) == .sharingAuthorized
        )
    }

    // MARK: - Écriture (RG33)

    // Dates de la copie dans Santé. Une séance qui finirait dans le futur (début = maintenant, cas par défaut
    // de l'éditeur) est copiée sur [maintenant − durée, maintenant] ; l'API garde performedAt tel quel.
    static func workoutInterval(start: Date, durationMin: Int, now: Date) -> DateInterval {
        let duration = TimeInterval(durationMin * 60)
        guard start.addingTimeInterval(duration) > now else { return DateInterval(start: start, duration: duration) }
        return DateInterval(start: now.addingTimeInterval(-duration), duration: duration)
    }

    func saveWorkout(compendiumCode: String, start: Date, durationMin: Int, kcal: Double?) async throws -> UUID? {
        guard isAvailable, durationMin > 0,
              store.authorizationStatus(for: Self.workoutType) == .sharingAuthorized else { return nil }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = HealthWorkoutTypeName.activityType(forCompendiumCode: compendiumCode)
        let interval = Self.workoutInterval(start: start, durationMin: durationMin, now: Date())
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        do {
            try await builder.beginCollection(at: interval.start)
            if let kcal, kcal > 0, store.authorizationStatus(for: Self.activeEnergyType) == .sharingAuthorized {
                let energy = HKQuantitySample(
                    type: Self.activeEnergyType,
                    quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                    start: interval.start,
                    end: interval.end
                )
                try await builder.addSamples([energy])
            }
            try await builder.endCollection(at: interval.end)
            let workout = try await builder.finishWorkout()
            return workout?.uuid
        } catch {
            // Collecte abandonnée : rien ne reste ouvert dans Santé (relecture du lot C, C4).
            builder.discardWorkout()
            throw error
        }
    }

    // Une pesée saisie aujourd'hui garde l'heure de la saisie ; un autre jour est daté à midi, heure du profil.
    func saveWeight(kg: Double, day: LocalDate, timeZone: TimeZone) async throws -> UUID? {
        guard isAvailable, kg > 0,
              store.authorizationStatus(for: Self.bodyMassType) == .sharingAuthorized else { return nil }
        let now = Date()
        let date = LocalDate(now, in: timeZone) == day ? now : day.noon(in: timeZone)
        let sample = HKQuantitySample(
            type: Self.bodyMassType,
            quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg),
            start: date,
            end: date
        )
        try await store.save(sample)
        return sample.uuid
    }

    // MARK: - Lecture (UC26)

    // Tout sauf ce que ZakFit a écrit.
    private static func notFromZakFit() -> NSPredicate {
        NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: [HKSource.default()]))
    }

    private static func window(from start: Date, to end: Date) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate),
            notFromZakFit(),
        ])
    }

    func workouts(from start: Date, to end: Date) async throws -> [HealthWorkoutSample] {
        guard isAvailable else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(Self.window(from: start, to: end))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let workouts = try await descriptor.result(for: store)
        return workouts.map { workout in
            let kcal = workout.statistics(for: Self.activeEnergyType)?.sumQuantity()?.doubleValue(for: .kilocalorie())
            return HealthWorkoutSample(
                uuid: workout.uuid,
                typeName: HealthWorkoutTypeName.name(for: workout.workoutActivityType),
                start: workout.startDate,
                duration: workout.duration,
                kcal: kcal
            )
        }
    }

    func weights(from start: Date, to end: Date) async throws -> [HealthWeightSample] {
        guard isAvailable else { return [] }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.bodyMassType, predicate: Self.window(from: start, to: end))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let samples = try await descriptor.result(for: store)
        return samples.map {
            HealthWeightSample(uuid: $0.uuid, date: $0.startDate, kg: $0.quantity.doubleValue(for: .gramUnit(with: .kilo)))
        }
    }

    // Somme par jour local (minuit du fuseau du profil), sans l'énergie écrite avec les séances de ZakFit.
    func activeEnergy(from start: Date, to end: Date, timeZone: TimeZone) async throws -> [HealthEnergyDay] {
        guard isAvailable else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let firstDay = calendar.startOfDay(for: start)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: firstDay, end: end, options: []),
            Self.notFromZakFit(),
        ])
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: Self.activeEnergyType, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: firstDay,
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)
        var days: [HealthEnergyDay] = []
        collection.enumerateStatistics(from: firstDay, to: end) { statistics, _ in
            guard let kcal = statistics.sumQuantity()?.doubleValue(for: .kilocalorie()) else { return }
            days.append(HealthEnergyDay(day: LocalDate(statistics.startDate, in: timeZone), kcal: kcal))
        }
        return days
    }
}
