import Foundation

// Racine de composition : assemble le client, les dépôts, le magasin de jeton et la session, vrais ou faux.
// Aucune logique d'écran ici.
struct AppEnvironment: Sendable {
    let tokenStore: any TokenStore
    let authRepository: any AuthRepository
    let profileRepository: any ProfileRepository
    let healthConsentRepository: any HealthConsentRepository
    let foodRepository: any FoodRepository
    let mealRepository: any MealRepository
    let dayRepository: any DayRepository
    let favoriteMealRepository: any FavoriteMealRepository
    let activityRepository: any ActivityRepository
    // Lot Profil (jalon 3).
    let healthProfileRepository: any HealthProfileRepository
    let calorieGoalRepository: any CalorieGoalRepository
    let activityGoalRepository: any ActivityGoalRepository
    let weighInRepository: any WeighInRepository
    // Lot H (historique, 09/12).
    let historyRepository: any HistoryRepository
    let reminderSettingsRepository: any ReminderSettingsRepository
    let notificationScheduler: any NotificationScheduler
    let healthService: any HealthService
    // Lecture dans Santé et import vers l'API (lot HealthKit) : bilan et fenêtre gardés en mémoire pour la session.
    let healthReader: any HealthDataReader
    let healthImport: HealthImportStore
    // Retour au premier plan ou import Santé : les onglets relisent l'API (relecture logique, I3).
    let dataRefresh: DataRefreshSignal
    // Lot D (09/12) : tableau de bord de l'onglet Aujourd'hui.
    let dashboardRepository: any DashboardRepository
    // Lot Photo (09/12) : analyse d'une photo de plat sur l'appareil (UC16). Le bouton n'apparaît que si elle est possible.
    let mealPhotoAnalyzer: any MealPhotoAnalyzing
    let clock: any Clock
    let session: SessionStore
    // Vrai pour l'environnement de la visite sans compte (AppEnvironment.guestTour) : données d'exemple, aucun réseau.
    let isGuestTour: Bool

    @MainActor
    init(
        tokenStore: any TokenStore,
        authRepository: any AuthRepository,
        profileRepository: any ProfileRepository,
        healthConsentRepository: any HealthConsentRepository,
        foodRepository: any FoodRepository,
        mealRepository: any MealRepository,
        dayRepository: any DayRepository,
        favoriteMealRepository: any FavoriteMealRepository,
        activityRepository: any ActivityRepository,
        healthProfileRepository: any HealthProfileRepository,
        calorieGoalRepository: any CalorieGoalRepository,
        activityGoalRepository: any ActivityGoalRepository,
        weighInRepository: any WeighInRepository,
        reminderSettingsRepository: any ReminderSettingsRepository,
        notificationScheduler: any NotificationScheduler,
        healthService: any HealthService = UnavailableHealthService(),
        healthReader: any HealthDataReader = UnavailableHealthService(),
        healthImportRepository: any HealthImportRepository = UnavailableHealthImportRepository(),
        healthImportConsentRepository: (any HealthConsentRepository)? = nil,
        dashboardRepository: any DashboardRepository = UnavailableDashboardRepository(),
        historyRepository: any HistoryRepository = UnavailableHistoryRepository(),
        mealPhotoAnalyzer: any MealPhotoAnalyzing = SystemMealPhotoAnalyzer(),
        clock: any Clock,
        sessionState: SessionState = .launching,
        isGuestTour: Bool = false,
        onTokenSaved: @escaping @MainActor () -> Void = {}
    ) {
        self.tokenStore = tokenStore
        self.authRepository = authRepository
        self.profileRepository = profileRepository
        self.healthConsentRepository = healthConsentRepository
        self.foodRepository = foodRepository
        self.mealRepository = mealRepository
        self.dayRepository = dayRepository
        self.favoriteMealRepository = favoriteMealRepository
        self.activityRepository = activityRepository
        self.healthProfileRepository = healthProfileRepository
        self.calorieGoalRepository = calorieGoalRepository
        self.activityGoalRepository = activityGoalRepository
        self.weighInRepository = weighInRepository
        self.historyRepository = historyRepository
        self.reminderSettingsRepository = reminderSettingsRepository
        self.notificationScheduler = notificationScheduler
        self.healthService = healthService
        self.healthReader = healthReader
        self.healthImport = HealthImportStore(importer: HealthImporter(
            reader: healthReader,
            repository: healthImportRepository,
            consentRepository: healthImportConsentRepository ?? healthConsentRepository,
            clock: clock
        ))
        self.dataRefresh = DataRefreshSignal()
        self.dashboardRepository = dashboardRepository
        self.mealPhotoAnalyzer = mealPhotoAnalyzer
        self.clock = clock
        self.isGuestTour = isGuestTour
        self.session = SessionStore(
            tokenStore: tokenStore,
            authRepository: authRepository,
            profileRepository: profileRepository,
            initialState: sessionState,
            onTokenSaved: onTokenSaved
        )
    }

    // Dépendances réelles : API locale (API_BASE_URL de l'Info.plist) et Trousseau.
    @MainActor
    static func live(bundle: Bundle = .main) -> AppEnvironment {
        guard let baseURL = APIClient.baseURL(in: bundle) else {
            preconditionFailure("API_BASE_URL manque ou n'est pas une adresse valable dans l'Info.plist.")
        }
        let tokenStore = KeychainTokenStore(service: bundle.bundleIdentifier ?? "com.zakfit.app")
        let client = APIClient(baseURL: baseURL, tokenStore: tokenStore)
        let health = HealthKitService()
        return AppEnvironment(
            tokenStore: tokenStore,
            authRepository: APIAuthRepository(client: client, tokenStore: tokenStore),
            profileRepository: APIProfileRepository(client: client, tokenStore: tokenStore),
            healthConsentRepository: APIHealthConsentRepository(client: client),
            foodRepository: APIFoodRepository(client: client),
            mealRepository: APIMealRepository(client: client),
            dayRepository: APIDayRepository(client: client),
            favoriteMealRepository: APIFavoriteMealRepository(client: client),
            activityRepository: APIActivityRepository(client: client),
            healthProfileRepository: APIHealthProfileRepository(client: client),
            calorieGoalRepository: APICalorieGoalRepository(client: client),
            activityGoalRepository: APIActivityGoalRepository(client: client),
            weighInRepository: APIWeighInRepository(client: client),
            reminderSettingsRepository: APIReminderSettingsRepository(client: client),
            notificationScheduler: LocalNotificationScheduler(),
            healthService: health,
            healthReader: health,
            healthImportRepository: APIHealthImportRepository(client: client),
            dashboardRepository: APIDashboardRepository(client: client),
            historyRepository: APIHistoryRepository(client: client),
            clock: SystemClock(),
            onTokenSaved: { FirstLaunchTokenPurge.markDone(defaults: .standard) }
        )
    }

    #if DEBUG
    // Faux en mémoire, pour les aperçus et les tests. `signedIn` place un jeton factice.
    // L'analyse de photo reste celle de l'appareil (rien n'est écrit) ; les tests passent un faux.
    @MainActor
    static func preview(
        profile: UserProfile = .sample,
        signedIn: Bool = false,
        sessionState: SessionState = .launching,
        mealPhotoAnalyzer: any MealPhotoAnalyzing = SystemMealPhotoAnalyzer()
    ) -> AppEnvironment {
        let tokenStore = InMemoryTokenStore(token: signedIn ? FakeAuthRepository.fakeToken : nil)
        let clock = SystemClock()
        // Un seul faux pour les repas et le jour : un repas créé apparaît dans la journée.
        let meals = FakeMealRepository(clock: clock, timeZone: TimeZone(identifier: profile.timeZone) ?? .current)
        // Santé simulée : quelques données à importer, et l'accord du profil pour l'import.
        let health = FakeHealthService.sample(now: clock.now(), timeZone: TimeZone(identifier: profile.timeZone) ?? .current)
        let importConsents = profile.healthConsentActive
            ? [HealthConsent(id: UUID(), textVersion: HealthConsent.currentTextVersion, grantedAt: clock.now(), withdrawnAt: nil)]
            : []
        // Un seul drapeau de consentement pour les faux du profil : le retrait se voit partout.
        let consent = FakeConsentFlag(isActive: profile.healthConsentActive)
        let today = LocalDate(clock.now(), in: TimeZone(identifier: profile.timeZone) ?? .current)
        // Partagés avec le faux tableau de bord : une séance ou un objectif saisis s'y voient (lot D).
        let activities = FakeActivityRepository(
            clock: clock,
            timeZone: TimeZone(identifier: profile.timeZone) ?? .current,
            hasConsent: profile.healthConsentActive
        )
        let activityGoals = FakeActivityGoalRepository(clock: clock)
        // L'historique lit les mêmes faux repas et séances : une saisie dans un onglet s'y retrouve.
        let history = FakeHistoryRepository(
            meals: meals,
            activities: activities,
            clock: clock,
            timeZone: TimeZone(identifier: profile.timeZone) ?? .current
        )
        return AppEnvironment(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(
                registerResult: .success(profile),
                logInResult: .success(profile),
                tokenStore: tokenStore
            ),
            profileRepository: FakeProfileRepository(result: .success(profile), tokenStore: tokenStore),
            healthConsentRepository: FakeHealthConsentRepository(
                consents: profile.healthConsentActive
                    ? [HealthConsent(id: UUID(), textVersion: HealthConsent.currentTextVersion, grantedAt: clock.now(), withdrawnAt: nil)]
                    : [],
                onWithdraw: { consent.isActive = false },
                onGrant: { consent.isActive = true }
            ),
            foodRepository: FakeFoodRepository(),
            mealRepository: meals,
            dayRepository: meals,
            favoriteMealRepository: FakeFavoriteMealRepository(),
            activityRepository: activities,
            healthProfileRepository: FakeHealthProfileRepository(consent: consent),
            calorieGoalRepository: FakeCalorieGoalRepository(
                goal: profile.calorieGoalDefined ? .sampleComputed : nil,
                consent: consent
            ),
            activityGoalRepository: activityGoals,
            weighInRepository: FakeWeighInRepository(weighIns: WeighIn.samples(today: today), consent: consent),
            reminderSettingsRepository: FakeReminderSettingsRepository(),
            notificationScheduler: FakeNotificationScheduler(),
            healthService: health,
            healthReader: health,
            healthImportRepository: FakeHealthImportRepository(consentActive: profile.healthConsentActive),
            healthImportConsentRepository: FakeHealthConsentRepository(consents: importConsents, clock: clock),
            dashboardRepository: FakeDashboardRepository(
                days: meals,
                activities: activities,
                activityGoals: activityGoals,
                clock: clock,
                timeZone: TimeZone(identifier: profile.timeZone) ?? .current,
                activeEnergyKcal: profile.healthConsentActive ? 412 : nil
            ),
            historyRepository: history,
            mealPhotoAnalyzer: mealPhotoAnalyzer,
            clock: clock,
            sessionState: sessionState
        )
    }
    #endif

    // Au premier lancement après une installation, efface un jeton resté dans le Trousseau.
    func purgeTokenAfterInstall(defaults: UserDefaults = .standard) throws {
        try FirstLaunchTokenPurge.run(defaults: defaults, tokenStore: tokenStore)
    }
}
