import Foundation

// Source de l'instant présent, injectée comme dans l'API. Ce protocole masque le Clock
// de la bibliothèque standard dans le module : écrire Swift.Clock pour celui-là.
protocol Clock: Sendable {
    func now() -> Date
}

struct SystemClock: Clock {
    func now() -> Date { Date() }
}

#if DEBUG
// Horloge arrêtée, pour les tests et les aperçus.
struct FixedClock: Clock {
    let instant: Date

    func now() -> Date { instant }
}
#endif
