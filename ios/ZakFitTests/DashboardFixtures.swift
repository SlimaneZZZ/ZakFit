import Foundation
@testable import ZakFit

// Réponses de GET /appios/dashboard reprises des oracles du backend (DashboardTests.dashboardOracle,
// 02/12/2026, cible manuelle 2 640 kcal, objectif cardio 150 min par semaine).
enum DashboardFixtures {
    static let goalID = UUID(uuidString: "0d9a1c55-3e1f-4b8e-9a77-1f2d3c4b5a60")!
    static let cardioID = UUID(uuidString: "4b1e2f30-7c6d-4e5f-8a9b-0c1d2e3f4a5b")!
    static let runningID = UUID(uuidString: "9f8e7d6c-5b4a-4392-8170-6f5e4d3c2b1a")!

    // Référentiel réduit : la course à pied de la suggestion, dans la catégorie cardio de l'objectif.
    static let running = ActivityType(
        id: runningID, compendiumCode: "12150", name: LocalizedName(fr: "Course à pied", en: "Running"),
        met: Decimal(string: "8")!, difficulty: .hard, categoryID: cardioID
    )
    static let categories = [
        ActivityCategory(id: cardioID, code: "cardio", name: LocalizedName(fr: "Cardio", en: "Cardio"), types: [running]),
    ]

    static let target = """
    {"kcalTarget":2640,"proteinGTarget":99,"carbsGTarget":317,"fatGTarget":109,"mode":"manual","effectiveFrom":"2026-12-02"}
    """

    static let goal = """
    {"activityGoalID":"\(goalID.uuidString.lowercased())","metric":"minutes","period":"week",\
    "activityCategoryID":"\(cardioID.uuidString.lowercased())","targetValue":150,"periodStart":"2026-11-30",\
    "periodEnd":"2026-12-06","achievedValue":75,"percent":50,"reached":false}
    """

    static let suggestion = """
    {"code":"activity_suggestion","macro":null,"missingG":null,"activityGoalID":"\(goalID.uuidString.lowercased())",\
    "activityTypeID":"\(runningID.uuidString.lowercased())","minutes":75,"kcal":726.25}
    """

    static let morningMacros = """
    [{"macro":"protein","consumedG":62.77,"targetG":99,"percent":63.4},\
    {"macro":"carbs","consumedG":66.46,"targetG":317,"percent":21},\
    {"macro":"fat","consumedG":26.05,"targetG":109,"percent":23.9}]
    """

    // 11 h : rien « du soir ».
    static let morning = """
    {"date":"2026-12-02","generatedAt":"2026-12-02T10:00:00Z",\
    "consumed":{"kcal":756.00,"proteinG":62.77,"carbsG":66.46,"fatG":26.05},"mealsCount":2,\
    "calorieTarget":\(target),"balanceKcal":-1884.00,"macros":\(morningMacros),\
    "burned":{"kcal":389,"sessions":2,"minutes":50,"incomplete":false},"activeEnergyKcal":620,"weekMinutes":95,\
    "activityGoals":[\(goal)],"alerts":[],"recommendations":[\(suggestion)]}
    """

    // 18 h : mêmes repas, alertes et conseils du soir.
    static let evening = """
    {"date":"2026-12-02","generatedAt":"2026-12-02T17:00:00Z",\
    "consumed":{"kcal":756.00,"proteinG":62.77,"carbsG":66.46,"fatG":26.05},"mealsCount":2,\
    "calorieTarget":\(target),"balanceKcal":-1884.00,"macros":\(morningMacros),\
    "burned":{"kcal":389,"sessions":2,"minutes":50,"incomplete":false},"activeEnergyKcal":620,"weekMinutes":95,\
    "activityGoals":[\(goal)],\
    "alerts":[{"code":"macro_low","macro":"protein","percent":63.4,"excessKcal":null},\
    {"code":"macro_low","macro":"carbs","percent":21,"excessKcal":null},\
    {"code":"macro_low","macro":"fat","percent":23.9,"excessKcal":null}],\
    "recommendations":[{"code":"macro_missing","macro":"protein","missingG":36.23,"activityGoalID":null,"activityTypeID":null,"minutes":null,"kcal":null},\
    {"code":"macro_missing","macro":"carbs","missingG":250.54,"activityGoalID":null,"activityTypeID":null,"minutes":null,"kcal":null},\
    {"code":"macro_missing","macro":"fat","missingG":82.95,"activityGoalID":null,"activityTypeID":null,"minutes":null,"kcal":null},\
    \(suggestion)]}
    """

    // Après un dîner de 2 000 kcal : dépassement de 116 kcal et lipides à 115,6 %.
    static let afterDinner = """
    {"date":"2026-12-02","generatedAt":"2026-12-02T10:00:00Z",\
    "consumed":{"kcal":2756.00,"proteinG":98.10,"carbsG":290.40,"fatG":126.00},"mealsCount":3,\
    "calorieTarget":\(target),"balanceKcal":116.00,\
    "macros":[{"macro":"protein","consumedG":98.10,"targetG":99,"percent":99.1},\
    {"macro":"carbs","consumedG":290.40,"targetG":317,"percent":91.6},\
    {"macro":"fat","consumedG":126.00,"targetG":109,"percent":115.6}],\
    "burned":{"kcal":389,"sessions":2,"minutes":50,"incomplete":true},"activeEnergyKcal":null,"weekMinutes":95,\
    "activityGoals":[\(goal)],\
    "alerts":[{"code":"calorie_goal_exceeded","macro":null,"percent":104.4,"excessKcal":116.00},\
    {"code":"macro_high","macro":"fat","percent":115.6,"excessKcal":null}],\
    "recommendations":[\(suggestion)]}
    """

    // Compte neuf : aucune cible, aucun repas, aucune séance.
    static let empty = """
    {"date":"2026-12-02","generatedAt":"2026-12-02T10:00:00Z",\
    "consumed":{"kcal":0,"proteinG":0,"carbsG":0,"fatG":0},"mealsCount":0,\
    "calorieTarget":null,"balanceKcal":null,"macros":[],\
    "burned":{"kcal":0,"sessions":0,"minutes":0,"incomplete":false},"activeEnergyKcal":null,"weekMinutes":0,\
    "activityGoals":[],"alerts":[],"recommendations":[]}
    """

    // Codes inconnus (version future de l'API) : écartés sans faire échouer le décodage.
    static let unknownCodes = """
    {"date":"2026-12-02","generatedAt":"2026-12-02T10:00:00Z",\
    "consumed":{"kcal":0,"proteinG":0,"carbsG":0,"fatG":0},"mealsCount":0,\
    "calorieTarget":null,"balanceKcal":null,"macros":[{"macro":"fiber","consumedG":3,"targetG":30,"percent":10}],\
    "burned":{"kcal":0,"sessions":0,"minutes":0,"incomplete":false},"activeEnergyKcal":null,"weekMinutes":0,\
    "activityGoals":[],\
    "alerts":[{"code":"sugar_high","macro":null,"percent":130,"excessKcal":null},\
    {"code":"macro_low","macro":"fiber","percent":10,"excessKcal":null},\
    {"code":"macro_high","macro":"fat","percent":null,"excessKcal":null}],\
    "recommendations":[{"code":"drink_water","macro":null,"missingG":null,"activityGoalID":null,"activityTypeID":null,"minutes":null,"kcal":null}]}
    """
}
