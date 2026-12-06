import Foundation
import Vapor

/// Découpage des séries des statistiques
enum StatsGranularity: String, Codable, Sendable {
    case day, week, month
}

/// Tableau de bord global du back-office (schéma AdminStatsResponse) : des agrégats seulement (RG45)
struct AdminStatsResponseDTO: Content {
    struct ByStatus: Content, Equatable {
        let active: Int
        let blocked: Int
        let suspended: Int
    }

    struct Users: Content, Equatable {
        let total: Int
        let registeredInPeriod: Int
        let activeInPeriod: Int
        let byStatus: ByStatus
    }

    struct Logins: Content, Equatable {
        let total: Int
        let averagePerActiveUser: Decimal
    }

    /// Schéma CountByKey
    struct CountByKey: Content, Equatable {
        let key: String
        let count: Int
    }

    struct Meals: Content, Equatable {
        let total: Int
        let byType: [CountByKey]
    }

    /// Schéma CategoryCount
    struct CategoryCount: Content, Equatable {
        let activityCategoryID: UUID
        let code: String
        let count: Int
        let minutes: Int
    }

    struct Activities: Content, Equatable {
        let total: Int
        let totalMinutes: Int
        let byCategory: [CategoryCount]
    }

    struct CalorieGoalModes: Content, Equatable {
        let computed: Int
        let manual: Int
    }

    struct Goals: Content, Equatable {
        let calorieGoalModes: CalorieGoalModes
        let usersWithActivityGoals: Int
        let activityGoalPeriodsEvaluated: Int
        let activityGoalPeriodsReached: Int
        let loggedDays: Int
        let loggedDaysWithinCalorieTarget: Int
    }

    /// Schéma StatsSeriesPoint
    struct SeriesPoint: Content, Equatable {
        let periodStart: LocalDate
        let registrations: Int
        let logins: Int
        let activeUsers: Int
        let meals: Int
        let activities: Int
    }

    /// Schéma DistributionGroup : `count` vaut null si le groupe est masqué (RG47)
    struct DistributionGroup: Content, Equatable {
        let key: String
        let count: Int?
        let masked: Bool

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(key, forKey: .key)
            try c.encode(count, forKey: .count)
            try c.encode(masked, forKey: .masked)
        }
    }

    /// Schéma Distribution : `total` vaut null si la répartition entière est masquée (RG47)
    struct Distribution: Content, Equatable {
        let total: Int?
        let masked: Bool
        let groups: [DistributionGroup]

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(total, forKey: .total)
            try c.encode(masked, forKey: .masked)
            try c.encode(groups, forKey: .groups)
        }
    }

    struct Distributions: Content, Equatable {
        let ageBands: Distribution
        let sex: Distribution
        let goalOrientation: Distribution
    }

    let from: LocalDate
    let to: LocalDate
    let granularity: StatsGranularity
    let minGroupSize: Int
    let users: Users
    let logins: Logins
    let meals: Meals
    let activities: Activities
    let goals: Goals
    let series: [SeriesPoint]
    let distributions: Distributions
}
