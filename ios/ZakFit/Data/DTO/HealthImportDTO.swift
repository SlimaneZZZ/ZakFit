import Foundation

// Corps et réponses des 3 routes d'import de Santé (UC26, RG33, RG39, RG40).
// La clé anti-doublon est l'UUID de l'objet HealthKit : la déduplication se fait côté API.

// Une séance lue dans Santé. `kcal` absent : l'API l'estime comme à la saisie.
struct HealthWorkoutInput: Encodable, Equatable, Sendable {
    let healthUUID: UUID
    // Nom du cas Swift de HKWorkoutActivityType (HealthWorkoutTypeName).
    let healthWorkoutType: String
    let performedAt: Date
    let durationMin: Int
    let kcal: Double?
}

struct ImportWorkoutsRequest: Encodable, Sendable {
    let workouts: [HealthWorkoutInput]
}

// Une pesée lue dans Santé, rattachée au jour local du fuseau du profil.
struct HealthWeighInInput: Encodable, Equatable, Sendable {
    let healthUUID: UUID
    let weighedOn: LocalDate
    let weightKg: Double
}

struct ImportWeighInsRequest: Encodable, Sendable {
    let weighIns: [HealthWeighInInput]
}

// Énergie active d'un jour local (somme lue dans Santé), affichée à part (RG40).
struct ActiveEnergyDayInput: Encodable, Equatable, Sendable {
    let day: LocalDate
    let kcal: Double
}

struct ImportActiveEnergyRequest: Encodable, Sendable {
    let days: [ActiveEnergyDayInput]
}

// Élément refusé par l'API, avec sa raison en français (gardée pour le diagnostic, comptée à l'écran).
struct ImportRejection: Decodable, Equatable, Sendable {
    let reference: String
    let reason: String
}

// Résultat de POST /appios/activities/import (schéma ActivityImportResult).
struct ActivityImportResult: Decodable, Equatable, Sendable {
    var received = 0
    var imported = 0
    var skippedDuplicates = 0
    var skippedIgnored = 0
    var skippedOwnSource = 0
    var skippedUnmapped = 0
    var rejected: [ImportRejection] = []

    // Cumul de plusieurs lots.
    static func + (lhs: Self, rhs: Self) -> Self {
        var sum = lhs
        sum.received += rhs.received
        sum.imported += rhs.imported
        sum.skippedDuplicates += rhs.skippedDuplicates
        sum.skippedIgnored += rhs.skippedIgnored
        sum.skippedOwnSource += rhs.skippedOwnSource
        sum.skippedUnmapped += rhs.skippedUnmapped
        sum.rejected += rhs.rejected
        return sum
    }
}

// Résultat de POST /appios/weigh-ins/import (schéma WeighInImportResult).
struct WeighInImportResult: Decodable, Equatable, Sendable {
    var received = 0
    var imported = 0
    var updated = 0
    var skippedDuplicates = 0
    var skippedIgnored = 0
    var skippedManualSameDay = 0
    var skippedOwnSource = 0
    var rejected: [ImportRejection] = []

    static func + (lhs: Self, rhs: Self) -> Self {
        var sum = lhs
        sum.received += rhs.received
        sum.imported += rhs.imported
        sum.updated += rhs.updated
        sum.skippedDuplicates += rhs.skippedDuplicates
        sum.skippedIgnored += rhs.skippedIgnored
        sum.skippedManualSameDay += rhs.skippedManualSameDay
        sum.skippedOwnSource += rhs.skippedOwnSource
        sum.rejected += rhs.rejected
        return sum
    }
}

// Résultat de POST /appios/active-energy-days/import (schéma ActiveEnergyImportResult).
struct ActiveEnergyImportResult: Decodable, Equatable, Sendable {
    var received = 0
    var imported = 0
    var updated = 0
    var rejected: [ImportRejection] = []

    static func + (lhs: Self, rhs: Self) -> Self {
        var sum = lhs
        sum.received += rhs.received
        sum.imported += rhs.imported
        sum.updated += rhs.updated
        sum.rejected += rhs.rejected
        return sum
    }
}
