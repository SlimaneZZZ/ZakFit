// Généré par docs/conception/modele/generer.py à partir du modèle, ne pas modifier à la main.
// Même source que docs/conception/sql/01-schema.sql.

import Fluent

// Ordre du script MPD : une table n'est créée qu'après celles qu'elle référence.
enum SchemaMigrations {
    static let all: [any Migration] = [
        CreateUser(),
        CreateHealthProfile(),
        CreateHealthConsent(),
        CreateAllergen(),
        CreateFoodGroup(),
        CreateFood(),
        CreateFoodPortion(),
        CreateMeal(),
        CreateMealItem(),
        CreateFavoriteMeal(),
        CreateFavoriteItem(),
        CreateActivityCategory(),
        CreateActivityType(),
        CreateActivity(),
        CreateDailyActiveEnergy(),
        CreateWeighIn(),
        CreateCalorieGoal(),
        CreateActivityGoal(),
        CreateReminderSetting(),
        CreateAdminAction(),
        CreateCalorieTargetHistory(),
        CreateMuscleGroup(),
        CreateLoginEvent(),
        CreateHealthProfileAllergen(),
        CreateFoodAllergen(),
        CreateActivityTypeMuscleGroup(),
    ]
}
