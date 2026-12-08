import Foundation

// Enregistre une pesée saisie (RG33, RG39, interface HealthService du 08/12) :
// avec un consentement actif, écrit d'abord dans Santé, puis envoie la pesée à l'API avec l'UUID Santé s'il existe.
// Un échec côté Santé ne fait jamais échouer la pesée : il est seulement signalé.
// Garde en mémoire la dernière pesée écrite dans Santé tant que l'API ne l'a pas acceptée :
// un nouvel essai (409 du jour puis « Remplacer », erreur réseau) réutilise son UUID au lieu
// d'écrire une deuxième fois dans Santé (relecture du lot B, P1).
@MainActor
final class WeighInRecorder {
    struct Outcome: Equatable, Sendable {
        let weighIn: WeighIn
        // Santé a refusé l'écriture (autorisation retirée, erreur) : une note discrète suffit.
        let healthWriteFailed: Bool
    }

    let repository: any WeighInRepository
    let healthService: any HealthService
    private var pendingHealthWrite: (day: LocalDate, kg: Decimal, healthUUID: UUID)?

    init(repository: any WeighInRepository, healthService: any HealthService) {
        self.repository = repository
        self.healthService = healthService
    }

    func record(
        kg: Decimal,
        day: LocalDate,
        timeZone: TimeZone,
        consentActive: Bool,
        replaceExisting: Bool
    ) async throws -> Outcome {
        var healthUUID: UUID?
        var healthWriteFailed = false
        if consentActive, let pending = pendingHealthWrite, pending.day == day, pending.kg == kg {
            healthUUID = pending.healthUUID
        } else if consentActive {
            do {
                let kilograms = NSDecimalNumber(decimal: kg).doubleValue
                healthUUID = try await healthService.saveWeight(kg: kilograms, day: day, timeZone: timeZone)
                pendingHealthWrite = healthUUID.map { (day, kg, $0) }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                healthWriteFailed = true
            }
        }
        let weighIn = try await repository.createWeighIn(
            day: day,
            weightKg: kg,
            healthUUID: healthUUID,
            replaceExisting: replaceExisting
        )
        pendingHealthWrite = nil
        return Outcome(weighIn: weighIn, healthWriteFailed: healthWriteFailed)
    }
}

// Saisie d'un poids : virgule ou point, 30 à 300 kg (RG13), 2 décimales au plus comme l'API.
enum WeightInput {
    static func kilograms(from text: String) -> Decimal? {
        guard let value = NutritionFormat.decimal(from: text), HealthBounds.weightKg.contains(value) else { return nil }
        return value.rounded(scale: 2)
    }

    static func text(_ kg: Decimal) -> String {
        kg.rounded(scale: 1).formatted(.number.precision(.fractionLength(0...1)))
    }
}
