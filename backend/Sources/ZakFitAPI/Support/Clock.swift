import Vapor

/// Source de l'instant présent. Les règles qui dépendent de l'heure la lisent ici, jamais avec Date().
protocol Clock: Sendable {
    func now() -> Date
}

struct SystemClock: Clock {
    func now() -> Date { Date() }
}

/// Horloge arrêtée, pour les tests
struct FixedClock: Clock {
    let instant: Date
    func now() -> Date { instant }
}

extension Application {
    private struct ClockKey: StorageKey {
        typealias Value = any Clock
    }

    var clock: any Clock {
        get { storage[ClockKey.self] ?? SystemClock() }
        set { storage[ClockKey.self] = newValue }
    }
}
