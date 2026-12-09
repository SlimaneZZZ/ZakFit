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

    func updateProfile(firstName: String?, lastName: String?, email: String?) async throws -> UserProfile { throw AppError.server }
    func changePassword(current: String, new: String, confirmation: String) async throws { throw AppError.server }
    func updateTimeZone(_ identifier: String) async throws -> UserProfile { throw AppError.server }
    func deleteAccount(password: String) async throws { throw AppError.server }
}

final class GatedHealthConsentRepository: HealthConsentRepository, Sendable {
    private let gate = Gate<HealthConsent>()

    func respond(_ result: Result<HealthConsent, AppError>) {
        gate.respond(result)
    }

    func fetchConsents() async throws -> [HealthConsent] { [] }
    func withdrawConsent() async throws -> ConsentWithdrawal { throw AppError.server }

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
    func foodGroups() async throws -> [FoodGroup] { [] }
    func createFood(_ draft: CustomFoodDraft) async throws -> FoodDetail { throw AppError.server }
    func deleteFood(id: UUID) async throws -> FoodDeletionOutcome { throw AppError.notFound }
}

// Favoris : la lecture d'un favori attend la réponse libérée par le test, même si la tâche est annulée
// (comme une réponse déjà en route) ; le reste répond tout de suite.
final class GatedFavoriteMealRepository: FavoriteMealRepository, Sendable {
    private let gate = Gate<FavoriteMeal>()
    let stored: [FavoriteMeal]

    init(favorites: [FavoriteMeal]) {
        stored = favorites
    }

    func respond(_ result: Result<FavoriteMeal, AppError>) {
        gate.respond(result)
    }

    func favorites() async throws -> [FavoriteMeal] { stored }
    func favorite(id: UUID) async throws -> FavoriteMeal { try await gate.wait() }
    func createFavorite(name: String, lines: [MealLineInput]) async throws -> FavoriteMeal { throw AppError.server }
    func renameFavorite(id: UUID, to name: String) async throws -> FavoriteMeal { throw AppError.server }
    func deleteFavorite(id: UUID) async throws {}
}

// Historique (relecture H m5) : chaque lecture attend la réponse libérée par le test, par clé
// (« from|to|groupBy » pour une période, la date pour un jour). Le test peut rendre une ancienne réponse en dernier.
final class GatedHistoryRepository: HistoryRepository, Sendable {
    let summaries = KeyedGates<HistorySummary>()
    let days = KeyedGates<HistoryDay>()
    private let calls = Mutex(0)

    static func key(_ from: String, _ to: String, _ groupBy: HistoryGroupBy) -> String {
        "\(from)|\(to)|\(groupBy.rawValue)"
    }

    var callCount: Int { calls.withLock { $0 } }

    // Attend que `count` lectures aient commencé.
    func waitForCalls(_ count: Int) async {
        while calls.withLock({ $0 }) < count {
            await Task.yield()
        }
    }

    func summary(from: LocalDate, to: LocalDate, groupBy: HistoryGroupBy) async throws -> HistorySummary {
        calls.withLock { $0 += 1 }
        return try await summaries.gate(Self.key(from.description, to.description, groupBy)).wait()
    }

    func day(_ date: LocalDate) async throws -> HistoryDay {
        calls.withLock { $0 += 1 }
        return try await days.gate(date.description).wait()
    }
}
