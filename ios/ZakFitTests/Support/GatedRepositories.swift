import Foundation
import Synchronization
@testable import ZakFit

// Réponses retenues jusqu'à ce que le test les libère, dans l'ordre des appels : on peut ainsi
// déconnecter ou reconnecter pendant qu'une requête est en route.
final class Gate<Value: Sendable>: Sendable {
    private struct State {
        var waiting: [CheckedContinuation<Result<Value, AppError>, Never>] = []
        var ready: [Result<Value, AppError>] = []
    }

    private let state = Mutex(State())

    func respond(_ result: Result<Value, AppError>) {
        let continuation = state.withLock { state in
            if state.waiting.isEmpty {
                state.ready.append(result)
                return nil as CheckedContinuation<Result<Value, AppError>, Never>?
            }
            return state.waiting.removeFirst()
        }
        continuation?.resume(returning: result)
    }

    func wait() async throws -> Value {
        let result = await withCheckedContinuation { continuation in
            let ready = state.withLock { state in
                if state.ready.isEmpty {
                    state.waiting.append(continuation)
                    return nil as Result<Value, AppError>?
                }
                return state.ready.removeFirst()
            }
            if let ready { continuation.resume(returning: ready) }
        }
        return try result.get()
    }
}

final class GatedProfileRepository: ProfileRepository, Sendable {
    private let gate = Gate<UserProfile>()

    func respond(_ result: Result<UserProfile, AppError>) {
        gate.respond(result)
    }

    func fetchProfile() async throws -> UserProfile {
        try await gate.wait()
    }
}

final class GatedHealthConsentRepository: HealthConsentRepository, Sendable {
    private let gate = Gate<HealthConsent>()

    func respond(_ result: Result<HealthConsent, AppError>) {
        gate.respond(result)
    }

    func fetchConsents() async throws -> [HealthConsent] { [] }

    func grantConsent(textVersion: String) async throws -> HealthConsent {
        try await gate.wait()
    }
}

// Laisse une tâche lancée atteindre son premier point d'attente.
func letTaskStart() async {
    for _ in 0..<20 { await Task.yield() }
}

// Une porte par clé (jour, ou texte et page) : le test libère les réponses dans l'ordre de son choix,
// par exemple la réponse d'une ancienne requête après celle de la plus récente.
final class KeyedGates<Value: Sendable>: Sendable {
    private let gates = Mutex<[String: Gate<Value>]>([:])

    func gate(_ key: String) -> Gate<Value> {
        gates.withLock { all in
            if let gate = all[key] { return gate }
            let gate = Gate<Value>()
            all[key] = gate
            return gate
        }
    }
}

final class GatedDayRepository: DayRepository, Sendable {
    let gates = KeyedGates<MealDay>()

    func day(_ date: LocalDate) async throws -> MealDay {
        try await gates.gate(date.description).wait()
    }
}

final class GatedFoodRepository: FoodRepository, Sendable {
    let gates = KeyedGates<Page<FoodSummary>>()

    static func key(_ text: String, page: Int = 1, per: Int, incompatible: Bool = false, onlyCustom: Bool = false) -> String {
        "\(text)|\(page)|\(per)|\(incompatible)|\(onlyCustom)"
    }

    func respond(_ key: String, _ page: Page<FoodSummary>) {
        gates.gate(key).respond(.success(page))
    }

    func searchFoods(_ query: FoodSearchQuery) async throws -> Page<FoodSummary> {
        let key = Self.key(
            query.text ?? "", page: query.page, per: query.per,
            incompatible: query.includeIncompatible, onlyCustom: query.onlyCustom
        )
        return try await gates.gate(key).wait()
    }

    func food(id: UUID) async throws -> FoodDetail { throw AppError.notFound }
    func allergens() async throws -> [Allergen] { [] }
}
