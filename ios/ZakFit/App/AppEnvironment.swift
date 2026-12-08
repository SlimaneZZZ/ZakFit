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
    let healthService: any HealthService
    let clock: any Clock
    let session: SessionStore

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
        healthService: any HealthService = UnavailableHealthService(),
        clock: any Clock,
        sessionState: SessionState = .launching,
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
        self.healthService = healthService
        self.clock = clock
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
        return AppEnvironment(
            tokenStore: tokenStore,
            authRepository: APIAuthRepository(client: client, tokenStore: tokenStore),
            profileRepository: APIProfileRepository(client: client),
            healthConsentRepository: APIHealthConsentRepository(client: client),
            foodRepository: APIFoodRepository(client: client),
            mealRepository: APIMealRepository(client: client),
            dayRepository: APIDayRepository(client: client),
            favoriteMealRepository: APIFavoriteMealRepository(client: client),
            clock: SystemClock(),
            onTokenSaved: { FirstLaunchTokenPurge.markDone(defaults: .standard) }
        )
    }

    #if DEBUG
    // Faux en mémoire, pour les aperçus et les tests. `signedIn` place un jeton factice.
    @MainActor
    static func preview(
        profile: UserProfile = .sample,
        signedIn: Bool = false,
        sessionState: SessionState = .launching
    ) -> AppEnvironment {
        let tokenStore = InMemoryTokenStore(token: signedIn ? FakeAuthRepository.fakeToken : nil)
        let clock = SystemClock()
        // Un seul faux pour les repas et le jour : un repas créé apparaît dans la journée.
        let meals = FakeMealRepository(clock: clock, timeZone: TimeZone(identifier: profile.timeZone) ?? .current)
        return AppEnvironment(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(
                registerResult: .success(profile),
                logInResult: .success(profile),
                tokenStore: tokenStore
            ),
            profileRepository: FakeProfileRepository(result: .success(profile)),
            healthConsentRepository: FakeHealthConsentRepository(),
            foodRepository: FakeFoodRepository(),
            mealRepository: meals,
            dayRepository: meals,
            favoriteMealRepository: FakeFavoriteMealRepository(),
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
