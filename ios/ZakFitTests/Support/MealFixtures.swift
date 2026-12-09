import Foundation

// Réponses JSON de l'API pour les repas et les aliments, au format de Vapor (nombres JSON, champs facultatifs à null).
enum MealFixtures {
    static let mealID = "6d1f3c2a-8b4e-4f1a-9c7d-2e5b8a0f4c11"
    static let oatLineID = "1a2b3c4d-5e6f-4a1b-8c2d-3e4f5a6b7c01"
    static let eggLineID = "1a2b3c4d-5e6f-4a1b-8c2d-3e4f5a6b7c02"
    static let oatFoodID = "f00d0000-0000-4000-8000-000000032140"
    static let eggFoodID = "f00d0000-0000-4000-8000-000000022000"
    static let eggPortionID = "90470000-0000-4000-8000-022000000001"

    // Ligne en grammes, sans `ciqualCode` (réponse d'avant le 07/12), et ligne en unités avec `ciqualCode`.
    static let mealJSON = """
    {"id":"\(mealID)","mealType":"breakfast","eatenOn":"2026-12-07","origin":"manual",\
    "items":[\
    {"id":"\(oatLineID)","foodID":"\(oatFoodID)","foodNameFr":"Flocons d'avoine","foodNameEn":"Oat flakes",\
    "foodIsArchived":false,"quantityG":60,"foodPortionID":null,"portionLabelFr":null,"portionLabelEn":null,\
    "portionCount":null,"kcal":221.4,"proteinG":6.84,"carbsG":34.62,"fatG":4.69,"estimatedG":null},\
    {"id":"\(eggLineID)","foodID":"\(eggFoodID)","ciqualCode":"22000","foodNameFr":"Oeuf cru","foodNameEn":"Egg, raw",\
    "foodIsArchived":false,"quantityG":100,"foodPortionID":"\(eggPortionID)",\
    "portionLabelFr":"1 œuf moyen (calibre US « large »)","portionLabelEn":"1 medium egg (US large)",\
    "portionCount":2,"kcal":140,"proteinG":12.8,"carbsG":0.06,"fatG":9.83,"estimatedG":null}],\
    "totals":{"kcal":361.4,"proteinG":19.64,"carbsG":34.68,"fatG":14.52},\
    "createdAt":"2026-12-07T07:10:00Z","updatedAt":"2026-12-07T07:10:00Z"}
    """

    static let mealDaysJSON = """
    {"from":"2026-12-07","to":"2026-12-07","days":[{"date":"2026-12-07","meals":[\(mealJSON)],\
    "totals":{"kcal":361.4,"proteinG":19.64,"carbsG":34.68,"fatG":14.52}}],\
    "totals":{"kcal":361.4,"proteinG":19.64,"carbsG":34.68,"fatG":14.52}}
    """

    // Forme réelle de GET /appios/history/days/{date} (C8, 09/12) : `burned` = {kcal, sessions, minutes, incomplete}.
    static func historyDayJSON(target: String?) -> String {
        """
        {"date":"2026-12-07","meals":[\(mealJSON)],"consumed":{"kcal":361.4,"proteinG":19.64,"carbsG":34.68,"fatG":14.52},\
        "activities":[],"burned":{"kcal":0,"sessions":0,"minutes":0,"incomplete":false},"activeEnergyKcal":null,\
        "calorieTarget":\(target ?? "null"),"weighIn":null}
        """
    }

    static let calorieTargetJSON = """
    {"kcalTarget":2440,"proteinGTarget":92,"carbsGTarget":293,"fatGTarget":100,"mode":"computed","effectiveFrom":"2026-11-07"}
    """

    // Un résultat incompatible (arachides) avec code CIQUAL, et un aliment personnalisé sans `ciqualCode`.
    static let foodPageJSON = """
    {"items":[\
    {"id":"f00d0000-0000-4000-8000-000000015202","ciqualCode":"15202","nameFr":"Beurre de cacahuète ou pâte d'arachide",\
    "nameEn":"Peanut butter or peanut paste","kcal100g":643,"protein100g":25.4,"carbs100g":17.3,"fat100g":51.4,\
    "foodGroupID":"9a39fb58-750f-59af-99e1-b84de0262213","isCustom":false,"isArchived":false,\
    "compatibility":{"status":"incompatible","conflicts":[{"kind":"allergen","code":"arachides"}],"notices":[]}},\
    {"id":"f00d0000-0000-4000-8000-c05700000001","nameFr":"Pancakes protéinés maison","nameEn":null,\
    "kcal100g":220,"protein100g":28.9,"carbs100g":25,"fat100g":0.023,"foodGroupID":null,"isCustom":true,"isArchived":false,\
    "compatibility":{"status":"unverified","conflicts":[],"notices":["labels_not_verified"]}}],\
    "metadata":{"page":1,"per":2,"total":3}}
    """

    static let foodDetailJSON = """
    {"id":"\(eggFoodID)","ciqualCode":"22000","nameFr":"Oeuf cru","nameEn":"Egg, raw",\
    "kcal100g":140,"protein100g":12.8,"carbs100g":0.06,"fat100g":9.83,"fiber100g":0,"alcohol100g":null,\
    "containsMeat":false,"containsPork":false,"containsAnimalProduct":true,"containsAlcohol":false,\
    "labelsVerified":true,"isArchived":false,"isCustom":false,\
    "foodGroup":{"id":"9a39fb58-750f-59af-99e1-b84de0262213","ciqualGroupCode":"04","nameFr":"viandes, oeufs, poissons","nameEn":"Meat, eggs and fish"},\
    "allergens":[{"id":"6f533ee4-c33e-5487-b5ca-84b3070fc3e6","code":"oeufs","nameFr":"Œufs","nameEn":"Eggs"}],\
    "portions":[{"id":"\(eggPortionID)","labelFr":"1 œuf moyen (calibre US « large »)","labelEn":"1 medium egg (US large)",\
    "grams":50,"provenance":"USDA SR Legacy fdc_id=171287"}],\
    "compatibility":{"status":"compatible","conflicts":[],"notices":[]},"createdAt":"2026-11-27T09:12:00Z"}
    """

    static let allergensJSON = """
    [{"id":"f1258d0d-f410-50f3-b5ee-931b4196064e","code":"gluten","nameFr":"Céréales contenant du gluten","nameEn":"Cereals containing gluten"},\
    {"id":"23f23c58-1f69-590b-a09f-1d1c36556b44","code":"arachides","nameFr":"Arachides","nameEn":"Peanuts"}]
    """
}
