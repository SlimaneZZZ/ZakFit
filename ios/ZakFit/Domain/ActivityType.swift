import Foundation

// Classe d'intensité du Compendium (RG29).
enum ActivityDifficulty: String, Codable, Sendable, CaseIterable {
    case easy
    case moderate
    case hard

    var title: LocalizedStringResource {
        switch self {
        case .easy:
            LocalizedStringResource("Facile", comment: "Difficulté d'un type d'activité (RG29).")
        case .moderate:
            LocalizedStringResource("Modérée", comment: "Difficulté d'un type d'activité (RG29).")
        case .hard:
            LocalizedStringResource("Difficile", comment: "Difficulté d'un type d'activité (RG29).")
        }
    }
}

// Type d'activité du référentiel (Compendium 2024), avec son MET brut (RG29).
struct ActivityType: Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let compendiumCode: String
    let name: LocalizedName
    let met: Decimal
    let difficulty: ActivityDifficulty
    let categoryID: UUID
}

// Catégorie d'activité et ses types non archivés, dans l'ordre de l'API.
struct ActivityCategory: Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let code: String
    let name: LocalizedName
    let types: [ActivityType]
}

extension Array where Element == ActivityCategory {
    func category(id: UUID?) -> ActivityCategory? {
        guard let id else { return nil }
        return first { $0.id == id }
    }

    func type(id: UUID) -> ActivityType? {
        lazy.flatMap(\.types).first { $0.id == id }
    }
}
