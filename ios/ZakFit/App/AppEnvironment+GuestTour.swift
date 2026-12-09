import Foundation

extension AppEnvironment {
    // Environnement de la visite sans compte (cas « Découvrir l'app ») : les vrais écrans sur les dépôts d'exemple.
    // Pas d'APIClient, pas de Trousseau, pas de HealthKit, pas de notification. Sa session est ouverte sur le profil
    // d'exemple et n'existe qu'en mémoire : elle disparaît avec l'environnement à la sortie de la visite.
    @MainActor
    static func guestTour(clock: any Clock = SystemClock(), timeZone: TimeZone = .current) -> AppEnvironment {
        let source = SampleSource(clock: clock, timeZone: timeZone)
        let meals = SampleMealRepository(source: source)
        let consents = SampleHealthConsentRepository()
        return AppEnvironment(
            tokenStore: SampleTokenStore(),
            authRepository: SampleAuthRepository(),
            profileRepository: SampleProfileRepository(source: source),
            healthConsentRepository: consents,
            foodRepository: SampleFoodRepository(),
            mealRepository: meals,
            dayRepository: meals,
            favoriteMealRepository: SampleFavoriteMealRepository(),
            activityRepository: SampleActivityRepository(source: source),
            healthProfileRepository: SampleHealthProfileRepository(source: source),
            calorieGoalRepository: SampleCalorieGoalRepository(source: source),
            activityGoalRepository: SampleActivityGoalRepository(source: source),
            weighInRepository: SampleWeighInRepository(source: source),
            reminderSettingsRepository: SampleReminderSettingsRepository(),
            notificationScheduler: SampleNotificationScheduler(),
            healthService: UnavailableHealthService(),
            healthReader: UnavailableHealthService(),
            healthImportRepository: UnavailableHealthImportRepository(),
            healthImportConsentRepository: consents,
            dashboardRepository: SampleDashboardRepository(source: source),
            historyRepository: SampleHistoryRepository(source: source),
            // L'analyse d'une photo n'écrit rien : elle reste celle de l'appareil.
            mealPhotoAnalyzer: SystemMealPhotoAnalyzer(),
            clock: clock,
            sessionState: .signedIn(SampleData.profile(timeZone: timeZone)),
            isGuestTour: true
        )
    }
}
