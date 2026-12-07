import Foundation

// Racine de composition : assemble le client, les dépôts, le magasin de jeton et la session, vrais ou faux.
// Aucune logique d'écran ici.
struct AppEnvironment: Sendable {
    let tokenStore: any TokenStore
    let authRepository: any AuthRepository
    let profileRepository: any ProfileRepository
    let healthConsentRepository: any HealthConsentRepository
    let clock: any Clock
    let session: SessionStore

    @MainActor
    init(
        tokenStore: any TokenStore,
        authRepository: any AuthRepository,
        profileRepository: any ProfileRepository,
        healthConsentRepository: any HealthConsentRepository,
        clock: any Clock,
        sessionState: SessionState = .launching,
        onTokenSaved: @escaping @MainActor () -> Void = {}
    ) {
        self.tokenStore = tokenStore
        self.authRepository = authRepository
        self.profileRepository = profileRepository
        self.healthConsentRepository = healthConsentRepository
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
        return AppEnvironment(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(
                registerResult: .success(profile),
                logInResult: .success(profile),
                tokenStore: tokenStore
            ),
            profileRepository: FakeProfileRepository(result: .success(profile)),
            healthConsentRepository: FakeHealthConsentRepository(),
            clock: SystemClock(),
            sessionState: sessionState
        )
    }
    #endif

    // Au premier lancement après une installation, efface un jeton resté dans le Trousseau.
    func purgeTokenAfterInstall(defaults: UserDefaults = .standard) throws {
        try FirstLaunchTokenPurge.run(defaults: defaults, tokenStore: tokenStore)
    }
}
