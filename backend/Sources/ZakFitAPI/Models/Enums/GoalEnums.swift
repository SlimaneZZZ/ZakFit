import Foundation

// Listes de valeurs des objectifs d'activité, des rappels et du tableau de bord (01-schema.sql, openapi.yaml).
// Les valeurs brutes sont celles de la base et du contrat.

/// RG37 : séances, minutes ou calories brûlées
enum GoalMetric: String, Codable, Sendable {
    case sessions, minutes, kcal
}

/// RG37 : jour, semaine ISO, ou séance (seulement pour les calories)
enum GoalPeriod: String, Codable, Sendable {
    case day, week, session
}

/// RG42 : un réglage par type et par utilisateur. L'ordre des cas est celui de la colonne ENUM.
enum ReminderKind: String, Codable, Sendable, CaseIterable {
    case workoutReminder = "workout_reminder"
    case weighInReminder = "weigh_in_reminder"
    case motivation
    case eveningEncouragement = "evening_encouragement"
}

/// RG36, RG41 : macros du tableau de bord, dans l'ordre d'affichage
enum Macro: String, Codable, Sendable, CaseIterable {
    case protein, carbs, fat
}
