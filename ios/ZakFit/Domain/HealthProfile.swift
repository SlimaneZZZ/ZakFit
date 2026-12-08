import Foundation

// Sexe, pour le calcul de Mifflin-St Jeor seulement (RG13).
enum Sex: String, Codable, Sendable, CaseIterable, Identifiable {
    case female
    case male

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .female: LocalizedStringResource("Femme", comment: "Sexe, pour le calcul de l'objectif.")
        case .male: LocalizedStringResource("Homme", comment: "Sexe, pour le calcul de l'objectif.")
        }
    }
}

// Niveau d'activité et son PAL (RG14) : 1,4 / 1,6 / 1,8 / 2,0.
enum ActivityLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    case low
    case moderate
    case active
    case veryActive = "very_active"

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .low: LocalizedStringResource("Sédentaire", comment: "Niveau d'activité (RG14), PAL 1,4.")
        case .moderate: LocalizedStringResource("Modéré", comment: "Niveau d'activité (RG14), PAL 1,6.")
        case .active: LocalizedStringResource("Actif", comment: "Niveau d'activité (RG14), PAL 1,8.")
        case .veryActive: LocalizedStringResource("Très actif", comment: "Niveau d'activité (RG14), PAL 2,0.")
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .low: LocalizedStringResource("Travail assis, peu de marche", comment: "Aide du niveau d'activité Sédentaire.")
        case .moderate: LocalizedStringResource("Un peu de marche, sport 1 à 2 fois par semaine", comment: "Aide du niveau d'activité Modéré.")
        case .active: LocalizedStringResource("Debout souvent, sport 3 à 5 fois par semaine", comment: "Aide du niveau d'activité Actif.")
        case .veryActive: LocalizedStringResource("Travail physique ou sport presque tous les jours", comment: "Aide du niveau d'activité Très actif.")
        }
    }
}

// Orientation de l'objectif (RG15) : perte − 500 kcal, maintien, prise + 300 kcal.
enum GoalOrientation: String, Codable, Sendable, CaseIterable, Identifiable {
    case lose
    case maintain
    case gain

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .lose: LocalizedStringResource("Perte", comment: "Orientation de l'objectif (RG15).")
        case .maintain: LocalizedStringResource("Maintien", comment: "Orientation de l'objectif (RG15).")
        case .gain: LocalizedStringResource("Prise de masse", comment: "Orientation de l'objectif (RG15).")
        }
    }
}

// Préférence de viande (RG16). Sans objet pour un régime végétarien.
enum MeatPreference: String, Codable, Sendable, CaseIterable, Identifiable {
    case standard
    case halal
    case kosher
    case noPork = "no_pork"

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .standard: LocalizedStringResource("Standard", comment: "Préférence de viande (RG16).")
        case .halal: LocalizedStringResource("Halal", comment: "Préférence de viande (RG16).")
        case .kosher: LocalizedStringResource("Casher", comment: "Préférence de viande (RG16).")
        case .noPork: LocalizedStringResource("Sans porc", comment: "Préférence de viande (RG16).")
        }
    }
}

// Profil de santé (GET /appios/health-profile), lisible seulement avec un consentement actif (RG10).
// Le poids n'y est pas stocké : c'est la dernière pesée (RG39).
struct HealthProfile: Equatable, Sendable {
    var birthYear: Int?
    var sex: Sex?
    var heightCm: Int?
    var activityLevel: ActivityLevel?
    var goalOrientation: GoalOrientation?
    var meatPreference: MeatPreference?
    var isVegetarian: Bool
    var isVegan: Bool
    var allergens: [Allergen]
    var currentWeightKg: Decimal?
    var currentWeightOn: LocalDate?
    // Année, sexe, taille, niveau, orientation et une pesée sont connus (RG34).
    var isComplete: Bool

    static let empty = HealthProfile(
        birthYear: nil, sex: nil, heightCm: nil, activityLevel: nil, goalOrientation: nil, meatPreference: nil,
        isVegetarian: false, isVegan: false, allergens: [], currentWeightKg: nil, currentWeightOn: nil, isComplete: false
    )
}

// Changements du profil de santé envoyés par PATCH : un champ nil n'est pas envoyé (inchangé).
struct HealthProfileChanges: Equatable, Sendable {
    var birthYear: Int?
    var sex: Sex?
    var heightCm: Int?
    var activityLevel: ActivityLevel?
    var goalOrientation: GoalOrientation?
    // Régime : envoyé en bloc (préférence, végétarien, végan, allergènes) quand `diet` est rempli.
    var diet: Diet?

    struct Diet: Equatable, Sendable {
        // nil efface la préférence (obligatoire pour un régime végétarien, RG16).
        var meatPreference: MeatPreference?
        var isVegetarian: Bool
        var isVegan: Bool
        var allergenIDs: [UUID]
    }
}

// Bornes de saisie du questionnaire (RG12, RG13), contrôlées aussi par l'API.
enum HealthBounds {
    static let heightCm = 100...250
    static let weightKg: ClosedRange<Decimal> = 30...300
    static let minimumBirthYear = 1900

    // 18 ans ou plus cette année (année de naissance au plus `année − 18`).
    static func birthYears(currentYear: Int) -> ClosedRange<Int> {
        minimumBirthYear...(currentYear - 18)
    }
}
