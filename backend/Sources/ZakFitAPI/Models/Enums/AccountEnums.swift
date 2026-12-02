import Foundation

// Listes de valeurs des colonnes ENUM du schéma (01-schema.sql). Les valeurs brutes sont celles de la base.

/// RG07
enum UserRole: String, Codable, Sendable {
    case user, admin
}

/// RG06
enum UserStatus: String, Codable, Sendable {
    case active, blocked, suspended
}

/// RG13, sert seulement à Mifflin-St Jeor
enum Sex: String, Codable, Sendable {
    case female, male
}

/// RG14, niveaux PAL de l'EFSA
enum ActivityLevel: String, Codable, Sendable {
    case low, moderate, active
    case veryActive = "very_active"
}

/// RG15
enum GoalOrientation: String, Codable, Sendable {
    case lose, maintain, gain
}

/// RG16
enum MeatPreference: String, Codable, Sendable {
    case standard, halal, kosher
    case noPork = "no_pork"
}

/// RG34, RG35
enum CalorieGoalMode: String, Codable, Sendable {
    case computed, manual
}
