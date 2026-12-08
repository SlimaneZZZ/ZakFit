import Foundation

// Libellé du mode de l'objectif calorique (enum de Meal.swift) : calculé (RG34) ou saisi (RG35).
extension CalorieGoalMode {
    var title: LocalizedStringResource {
        switch self {
        case .computed: LocalizedStringResource("Calculé", comment: "Puce de l'objectif calorique : calculé par ZakFit (RG34).")
        case .manual: LocalizedStringResource("Saisi", comment: "Puce de l'objectif calorique : saisi à la main (RG35).")
        }
    }
}

// Détail du calcul en mode calculé (02-formules) : REE de Mifflin-St Jeor, PAL, ajustement d'orientation.
struct CalorieComputation: Equatable, Sendable {
    let restingKcal: Int
    let pal: Decimal
    let totalKcal: Int
    let orientationAdjustmentKcal: Int
    let floorApplied: Bool
    let ceilingApplied: Bool
}

// Avertissements de l'API, affichés sans refuser (RG12, RG35, RG36).
enum CalorieGoalWarning: String, Sendable, Equatable {
    case belowRestingEnergy = "below_resting_energy"
    case macrosEnergyMismatch = "macros_energy_mismatch"
    case macrosOutsideANSES = "macros_outside_anses"
    case ageOutsideFormulaRange = "age_outside_formula_range"

    var message: LocalizedStringResource {
        switch self {
        case .belowRestingEnergy:
            LocalizedStringResource("Cet objectif est sous ta dépense de repos estimée.", comment: "Avertissement de l'objectif calorique (RG35).")
        case .macrosEnergyMismatch:
            LocalizedStringResource("Les macros ne correspondent pas à l'objectif à 10 % près.", comment: "Avertissement de l'objectif calorique (RG36).")
        case .macrosOutsideANSES:
            LocalizedStringResource("La répartition sort des repères de l'ANSES.", comment: "Avertissement de l'objectif calorique (RG36).")
        case .ageOutsideFormulaRange:
            LocalizedStringResource("Ton âge sort de la plage de la formule (19 à 78 ans) : le calcul est moins précis.", comment: "Avertissement de l'objectif calorique (RG12).")
        }
    }
}

// Objectif calorique (GET/PUT /appios/calorie-goal).
struct CalorieGoal: Equatable, Sendable {
    let mode: CalorieGoalMode
    let manualKcal: Int?
    let effectiveKcal: Int
    let computation: CalorieComputation?
    let proteinG: Int
    let carbsG: Int
    let fatG: Int
    let warnings: [CalorieGoalWarning]

    // Part de l'énergie de chaque macro, en pour cent arrondi (4, 4 et 9 kcal par gramme).
    func percent(ofGrams grams: Int, kcalPerGram: Int) -> Int {
        guard effectiveKcal > 0 else { return 0 }
        return Int((Double(grams * kcalPerGram) / Double(effectiveKcal) * 100).rounded())
    }
}

// Objectif calorique saisi : 1 200 à 6 000 kcal (RG35).
enum CalorieBounds {
    static let manualKcal = 1200...6000
}

// Métrique d'un objectif d'activité (RG37).
enum GoalMetric: String, Codable, Sendable, CaseIterable, Identifiable {
    case sessions
    case minutes
    case kcal

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .sessions: LocalizedStringResource("Séances", comment: "Métrique d'un objectif d'activité (RG37).")
        case .minutes: LocalizedStringResource("Minutes", comment: "Métrique d'un objectif d'activité (RG37).")
        case .kcal: LocalizedStringResource("Kcal brûlées", comment: "Métrique d'un objectif d'activité (RG37).")
        }
    }
}

// Période : jour, semaine ISO, ou séance pour les kcal seulement (RG37, décision Q7).
enum GoalPeriod: String, Codable, Sendable, CaseIterable, Identifiable {
    case day
    case week
    case session

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .day: LocalizedStringResource("Par jour", comment: "Période d'un objectif d'activité (RG37).")
        case .week: LocalizedStringResource("Par semaine", comment: "Période d'un objectif d'activité (RG37).")
        case .session: LocalizedStringResource("Par séance", comment: "Période d'un objectif d'activité, kcal seulement (RG37).")
        }
    }

    // « Par séance » n'existe que pour les kcal.
    static func available(for metric: GoalMetric) -> [GoalPeriod] {
        metric == .kcal ? allCases : [.day, .week]
    }
}

// Catégorie d'activité (GET /appios/activity-categories), pour cibler un objectif.
struct ActivityGoalCategory: Equatable, Hashable, Sendable, Identifiable {
    let id: UUID
    let code: String
    let name: LocalizedName
}

// Objectif d'activité en cours (RG37). Modifier crée une nouvelle version côté API.
struct ActivityGoal: Equatable, Sendable, Identifiable {
    let id: UUID
    let metric: GoalMetric
    let period: GoalPeriod
    let categoryID: UUID?
    let categoryCode: String?
    let targetValue: Int
    let validFrom: LocalDate
    let validTo: LocalDate?

    var isCurrent: Bool { validTo == nil }
}

// Progression d'un objectif sur sa période (tableau de bord du jour).
struct ActivityGoalProgress: Equatable, Sendable {
    let goalID: UUID
    let achieved: Decimal
    let percent: Decimal
    let reached: Bool
}

// Brouillon d'un nouvel objectif (39:940).
struct ActivityGoalDraft: Equatable, Sendable {
    var metric: GoalMetric
    var period: GoalPeriod
    var categoryID: UUID?
    var targetValue: Int
}

// Une pesée (RG39) : une par jour, la saisie l'emporte.
struct WeighIn: Equatable, Sendable, Identifiable {
    enum Source: String, Codable, Sendable {
        case manual
        case health
    }

    let id: UUID
    let weighedOn: LocalDate
    let weightKg: Decimal
    let source: Source
    let healthUUID: UUID?
}

// Type de rappel de l'API (RG42, décision Q3) : libellés adaptés, 18 h par défaut.
enum ReminderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case workoutReminder = "workout_reminder"
    case weighInReminder = "weigh_in_reminder"
    case motivation
    case eveningEncouragement = "evening_encouragement"

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .workoutReminder: LocalizedStringResource("Rappel de séance", comment: "Type de rappel (RG42).")
        case .weighInReminder: LocalizedStringResource("Rappel de pesée", comment: "Type de rappel (RG42).")
        case .motivation: LocalizedStringResource("Motivation", comment: "Type de rappel (RG42).")
        case .eveningEncouragement: LocalizedStringResource("Encouragement du soir", comment: "Type de rappel (RG42).")
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .workoutReminder: LocalizedStringResource("Si tu n'as pas encore bougé aujourd'hui", comment: "Aide du rappel de séance.")
        case .weighInReminder: LocalizedStringResource("Pour noter ta pesée du jour", comment: "Aide du rappel de pesée.")
        case .motivation: LocalizedStringResource("Un petit mot pour garder le cap", comment: "Aide du rappel de motivation.")
        case .eveningEncouragement: LocalizedStringResource("Un bilan positif en fin de journée", comment: "Aide de l'encouragement du soir.")
        }
    }

    // Texte de la notification locale.
    var notificationBody: LocalizedStringResource {
        switch self {
        case .workoutReminder: LocalizedStringResource("Une petite séance aujourd'hui ? Même 15 minutes comptent.", comment: "Notification : rappel de séance.")
        case .weighInReminder: LocalizedStringResource("Pense à noter ta pesée du jour.", comment: "Notification : rappel de pesée.")
        case .motivation: LocalizedStringResource("Chaque repas noté te rapproche de ton objectif.", comment: "Notification : motivation.")
        case .eveningEncouragement: LocalizedStringResource("Belle journée ! Jette un œil à ton bilan avant de dormir.", comment: "Notification : encouragement du soir.")
        }
    }

    var systemImage: String {
        switch self {
        case .workoutReminder: "figure.run"
        case .weighInReminder: "scalemass"
        case .motivation: "sparkles"
        case .eveningEncouragement: "moon.stars"
        }
    }
}

// Heure locale d'un rappel. L'API reçoit « HH:mm » et peut renvoyer « HH:mm:ss ».
struct ReminderTime: Equatable, Hashable, Sendable {
    let hour: Int
    let minute: Int

    static let defaultTime = ReminderTime(hour: 18, minute: 0)

    init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    init?(_ text: String) {
        let parts = text.split(separator: ":")
        guard parts.count == 2 || parts.count == 3,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        self.init(hour: hour, minute: minute)
    }

    // Format d'envoi.
    var apiText: String { String(format: "%02d:%02d", hour, minute) }
}

struct ReminderSetting: Equatable, Sendable, Identifiable {
    let kind: ReminderKind
    var isEnabled: Bool
    var time: ReminderTime

    var id: ReminderKind { kind }
}

// Résultat d'un retrait du consentement (RG11).
struct ConsentWithdrawal: Equatable, Sendable {
    let calorieGoalMode: CalorieGoalMode?
    let manualKcal: Int?
}
