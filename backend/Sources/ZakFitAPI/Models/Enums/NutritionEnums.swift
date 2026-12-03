import Foundation

// Listes de valeurs des colonnes ENUM des repas (01-schema.sql). Les valeurs brutes sont celles de la base.

/// RG23. L'ordre des cas est celui de l'affichage d'une journée.
enum MealType: String, Codable, Sendable, CaseIterable {
    case breakfast, lunch, dinner, snack

    /// Rang dans la journée, pour trier les repas d'un jour
    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// RG28
enum MealOrigin: String, Codable, Sendable {
    case manual, favorite, photo
}
