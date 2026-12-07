import Foundation

// Consentement santé (RG10). Il est actif tant que `withdrawnAt` est vide.
struct HealthConsent: Equatable, Sendable, Identifiable {
    // Version du texte affiché, la même en français et en anglais (contrat du socle).
    static let currentTextVersion = "2026-11-v1"

    let id: UUID
    let textVersion: String
    let grantedAt: Date
    let withdrawnAt: Date?

    var isActive: Bool { withdrawnAt == nil }
}
