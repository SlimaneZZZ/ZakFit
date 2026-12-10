import SwiftUI

// Les Services sont posés dans l'environnement SwiftUI par ZakFitApp, comme \.locale, et lus par les écrans
// avec @Environment(\.mealService). Ce sont des struct : `.environment(objet)` est réservé aux classes @Observable.
// La valeur par défaut sert aux aperçus SwiftUI : sans session, chaque Service montre les données d'exemple.
extension EnvironmentValues {
    @Entry var profileService = ProfileService(apiClient: .preview, keychain: .preview)
    @Entry var mealService = MealService(apiClient: .preview)
    @Entry var foodService = FoodService(apiClient: .preview)
    @Entry var favoriteMealService = FavoriteMealService(apiClient: .preview)
    @Entry var activityService = ActivityService(apiClient: .preview)
    @Entry var activityGoalService = ActivityGoalService(apiClient: .preview)
    @Entry var calorieGoalService = CalorieGoalService(apiClient: .preview)
    @Entry var healthProfileService = HealthProfileService(apiClient: .preview)
    @Entry var weighInService = WeighInService(apiClient: .preview)
    @Entry var reminderSettingsService = ReminderSettingsService(apiClient: .preview)
    @Entry var healthConsentService = HealthConsentService(apiClient: .preview)
    @Entry var dashboardService = DashboardService(apiClient: .preview)
    @Entry var historyService = HistoryService(apiClient: .preview)
    @Entry var healthKit = HealthKitService()
    @Entry var notifications = LocalNotificationScheduler()
}

extension APIClient {
    // Client des aperçus : jamais appelé, car sans session les Services restent sur les données d'exemple.
    static let preview = APIClient(baseURL: URL(string: "http://localhost")!, keychain: .preview)
}

extension KeychainService {
    static let preview = KeychainService(service: "com.zakfit.preview")
}
