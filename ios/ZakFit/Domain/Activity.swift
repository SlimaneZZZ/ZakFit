import Foundation

// État des calories d'une séance (RG31) : saisies, estimées par MET, ou non renseignées.
enum KcalStatus: String, Codable, Sendable {
    case entered
    case estimated
    case unknown
}

// Origine d'une séance (RG33) : saisie dans ZakFit, ou importée de Santé.
enum ActivitySource: String, Codable, Sendable {
    case manual
    case health
}

// Une séance, telle que l'API la renvoie. Le jour local est figé par l'API à l'enregistrement (RG38).
struct Activity: Equatable, Sendable, Identifiable {
    let id: UUID
    let performedAt: Date
    let performedOn: LocalDate
    let durationMin: Int
    let kcal: Decimal?
    let kcalStatus: KcalStatus
    let source: ActivitySource
    let healthUUID: UUID?
    let typeID: UUID
    let typeName: LocalizedName
    let categoryID: UUID
    let categoryCode: String
}

// Tris de la liste (RG32), valeurs du paramètre `sort` de l'API.
enum ActivitySort: String, Sendable, CaseIterable, Identifiable {
    case dateDesc = "date_desc"
    case dateAsc = "date_asc"
    case type
    case duration

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .dateDesc:
            LocalizedStringResource("Plus récentes", comment: "Tri des séances : les plus récentes d'abord.")
        case .dateAsc:
            LocalizedStringResource("Plus anciennes", comment: "Tri des séances : les plus anciennes d'abord.")
        case .type:
            LocalizedStringResource("Type", comment: "Tri des séances : par nom de type.")
        case .duration:
            LocalizedStringResource("Durée", comment: "Tri des séances : les plus longues d'abord.")
        }
    }

    // Les tris par date gardent les séances groupées par jour.
    var groupsByDay: Bool { self == .dateDesc || self == .dateAsc }
}

// Période de la liste, comptée en jours jusqu'à aujourd'hui inclus (RG32).
enum ActivityPeriod: Int, Sendable, CaseIterable, Identifiable {
    case last7Days = 7
    case last30Days = 30
    case last90Days = 90
    case all = 0

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .last7Days:
            LocalizedStringResource("7 derniers jours", comment: "Filtre des séances : période.")
        case .last30Days:
            LocalizedStringResource("30 derniers jours", comment: "Filtre des séances : période.")
        case .last90Days:
            LocalizedStringResource("90 derniers jours", comment: "Filtre des séances : période.")
        case .all:
            LocalizedStringResource("Toutes les dates", comment: "Filtre des séances : pas de période.")
        }
    }

    // Premier jour de la période, ou nil pour « Toutes les dates ».
    func firstDay(today: LocalDate) -> LocalDate? {
        guard rawValue > 0 else { return nil }
        return today.adding(days: -(rawValue - 1))
    }
}

// Durée minimale de la liste (RG32), en minutes ; 0 pour « toutes ».
enum ActivityMinDuration: Int, Sendable, CaseIterable, Identifiable {
    case any = 0
    case min15 = 15
    case min30 = 30
    case min60 = 60

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .any:
            LocalizedStringResource("Durée : toutes", comment: "Filtre des séances : pas de durée minimale.")
        case .min15:
            LocalizedStringResource("15 min et plus", comment: "Filtre des séances : durée minimale.")
        case .min30:
            LocalizedStringResource("30 min et plus", comment: "Filtre des séances : durée minimale.")
        case .min60:
            LocalizedStringResource("1 h et plus", comment: "Filtre des séances : durée minimale.")
        }
    }
}

// Demande d'une page de séances : filtres combinables et tri (RG32).
struct ActivityQuery: Equatable, Sendable {
    var categoryID: UUID?
    var from: LocalDate?
    var to: LocalDate?
    var minDuration: Int?
    var sort: ActivitySort = .dateDesc
    // Langue du tri par type (`lang`).
    var language: FoodSearchLanguage?
    var page = 1
    var per = 20
}

// Saisie d'une séance (RG29 à RG31). `kcal` vide demande l'estimation à l'API.
struct ActivityDraft: Equatable, Sendable {
    var typeID: UUID
    var performedAt: Date
    var durationMin: Int
    var kcal: Decimal?
}

// Modification d'une séance : seuls les champs changés sont envoyés (PATCH).
struct ActivityChanges: Equatable, Sendable {
    enum Kcal: Equatable, Sendable {
        // Calories inchangées : l'API réestime d'elle-même si le type ou la durée changent.
        case unchanged
        case entered(Decimal)
        // null explicite : nouvelle estimation, ou non renseignées (RG31).
        case reestimate
    }

    var typeID: UUID?
    var performedAt: Date?
    var durationMin: Int?
    var kcal: Kcal = .unchanged

    var isEmpty: Bool { typeID == nil && performedAt == nil && durationMin == nil && kcal == .unchanged }
}

// Raison d'une estimation impossible (RG10, RG31).
enum EstimateUnavailableReason: String, Codable, Sendable {
    case noConsent = "no_consent"
    case noWeight = "no_weight"
}

// Estimation par MET net, rien n'est enregistré (02-formules §6).
struct ActivityEstimate: Equatable, Sendable {
    let kcal: Decimal?
    let met: Decimal
    let weightKg: Decimal?
    let durationMin: Int
    let unavailableReason: EstimateUnavailableReason?
    let outsideFormulaAgeRange: Bool
}

// Carte « Cette semaine » : sommes des séances de la semaine ISO (RG38, RG40).
struct ActivityWeekSummary: Equatable, Sendable {
    let minutes: Int
    let sessions: Int
    let kcal: Decimal
    // Une séance au moins n'a pas de calories : le total est « incomplet » (RG31).
    let isIncomplete: Bool

    init(activities: [Activity]) {
        minutes = activities.reduce(0) { $0 + $1.durationMin }
        sessions = activities.count
        kcal = activities.compactMap(\.kcal).reduce(0, +)
        isIncomplete = activities.contains { $0.kcal == nil }
    }
}

extension LocalDate {
    // Lundi de la semaine ISO de ce jour (RG38).
    var isoWeekMonday: LocalDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let weekday = calendar.component(.weekday, from: noon(in: calendar.timeZone))
        // weekday : 1 = dimanche, 2 = lundi… 7 = samedi.
        return adding(days: -((weekday + 5) % 7))
    }
}
