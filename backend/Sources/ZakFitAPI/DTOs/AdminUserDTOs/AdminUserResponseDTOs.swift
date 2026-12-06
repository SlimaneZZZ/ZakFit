import Foundation
import Vapor

/// Objectif d'activité en cours, sans donnée de santé (schéma AdminActivityGoalSummary, RG45)
struct AdminActivityGoalSummaryDTO: Content {
    let metric: GoalMetric
    let period: GoalPeriod
    /// Vide pour toutes les activités
    let activityCategoryID: UUID?
    let activityCategoryCode: String?
    let targetValue: Int

    // Les champs facultatifs sont toujours présents dans le JSON, à null s'ils sont vides (contrat)
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(metric, forKey: .metric)
        try c.encode(period, forKey: .period)
        try c.encode(activityCategoryID, forKey: .activityCategoryID)
        try c.encode(activityCategoryCode, forKey: .activityCategoryCode)
        try c.encode(targetValue, forKey: .targetValue)
    }
}

/// Ligne de la liste des utilisateurs (schéma AdminUserSummary, RG45) : ni poids, ni allergènes, ni régimes,
/// ni orientation, ni valeur calculée. Le mode de l'objectif calorique est donné sans sa valeur.
struct AdminUserSummaryDTO: Content {
    let id: UUID
    let lastName: String
    let firstName: String
    let email: String
    let role: UserRole
    let status: UserStatus
    let blockedUntil: Date?
    let createdAt: Date
    /// Séances non ignorées
    let activitiesCount: Int
    let calorieGoalMode: CalorieGoalMode?
    let activityGoals: [AdminActivityGoalSummaryDTO]
    let lastLoginAt: Date?
    let loginsLast30Days: Int

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(lastName, forKey: .lastName)
        try c.encode(firstName, forKey: .firstName)
        try c.encode(email, forKey: .email)
        try c.encode(role, forKey: .role)
        try c.encode(status, forKey: .status)
        try c.encode(blockedUntil, forKey: .blockedUntil)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(activitiesCount, forKey: .activitiesCount)
        try c.encode(calorieGoalMode, forKey: .calorieGoalMode)
        try c.encode(activityGoals, forKey: .activityGoals)
        try c.encode(lastLoginAt, forKey: .lastLoginAt)
        try c.encode(loginsLast30Days, forKey: .loginsLast30Days)
    }
}

/// Fiche d'un utilisateur (schéma AdminUserDetail) : la ligne de la liste et des compteurs d'usage
struct AdminUserDetailDTO: Content {
    let id: UUID
    let lastName: String
    let firstName: String
    let email: String
    let role: UserRole
    let status: UserStatus
    let blockedUntil: Date?
    let createdAt: Date
    let activitiesCount: Int
    let calorieGoalMode: CalorieGoalMode?
    let activityGoals: [AdminActivityGoalSummaryDTO]
    let lastLoginAt: Date?
    let loginsLast30Days: Int
    let mealsCount: Int
    let favoriteMealsCount: Int
    let customFoodsCount: Int

    init(_ summary: AdminUserSummaryDTO, mealsCount: Int, favoriteMealsCount: Int, customFoodsCount: Int) {
        id = summary.id
        lastName = summary.lastName
        firstName = summary.firstName
        email = summary.email
        role = summary.role
        status = summary.status
        blockedUntil = summary.blockedUntil
        createdAt = summary.createdAt
        activitiesCount = summary.activitiesCount
        calorieGoalMode = summary.calorieGoalMode
        activityGoals = summary.activityGoals
        lastLoginAt = summary.lastLoginAt
        loginsLast30Days = summary.loginsLast30Days
        self.mealsCount = mealsCount
        self.favoriteMealsCount = favoriteMealsCount
        self.customFoodsCount = customFoodsCount
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(lastName, forKey: .lastName)
        try c.encode(firstName, forKey: .firstName)
        try c.encode(email, forKey: .email)
        try c.encode(role, forKey: .role)
        try c.encode(status, forKey: .status)
        try c.encode(blockedUntil, forKey: .blockedUntil)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(activitiesCount, forKey: .activitiesCount)
        try c.encode(calorieGoalMode, forKey: .calorieGoalMode)
        try c.encode(activityGoals, forKey: .activityGoals)
        try c.encode(lastLoginAt, forKey: .lastLoginAt)
        try c.encode(loginsLast30Days, forKey: .loginsLast30Days)
        try c.encode(mealsCount, forKey: .mealsCount)
        try c.encode(favoriteMealsCount, forKey: .favoriteMealsCount)
        try c.encode(customFoodsCount, forKey: .customFoodsCount)
    }
}
