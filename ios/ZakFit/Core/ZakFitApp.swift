import SwiftUI

@main
struct ZakFitApp: App {

    @State private var sessionStore: SessionStore
    @State private var healthImportStore: HealthImportStore
    @Environment(\.scenePhase) private var scenePhase
    // Vrai entre le passage en arrière-plan et le retour : une alerte ou le Centre de contrôle
    // ne relance ni la relecture du profil ni l'import Santé.
    @State private var cameFromBackground = false

    private let keychain: KeychainService
    private let profileService: ProfileService
    private let mealService: MealService
    private let foodService: FoodService
    private let favoriteMealService: FavoriteMealService
    private let activityService: ActivityService
    private let activityGoalService: ActivityGoalService
    private let calorieGoalService: CalorieGoalService
    private let healthProfileService: HealthProfileService
    private let weighInService: WeighInService
    private let reminderSettingsService: ReminderSettingsService
    private let healthConsentService: HealthConsentService
    private let dashboardService: DashboardService
    private let historyService: HistoryService
    private let healthKit: HealthKitService
    private let notifications = LocalNotificationScheduler()

    init() {
        // Adresse de l'API lue dans l'Info.plist, qui la reprend du .xcconfig.
        guard let baseURL = APIClient.baseURL(in: .main) else {
            preconditionFailure("API_BASE_URL manque ou n'est pas une adresse valable dans l'Info.plist.")
        }
        let keychain = KeychainService(service: Bundle.main.bundleIdentifier ?? "com.zakfit.app")
        let apiClient = APIClient(baseURL: baseURL, keychain: keychain)
        let sessionStore = SessionStore(service: AuthService(apiClient: apiClient, keychain: keychain), keychain: keychain)
        // Un seul HKHealthStore et un seul Service de consentement pour toute l'app.
        let healthKit = HealthKitService()
        let healthConsentService = HealthConsentService(apiClient: apiClient, sessionStore: sessionStore)

        self.keychain = keychain
        _sessionStore = State(initialValue: sessionStore)
        // Chaque Service connaît la session : pendant la visite, il lit les données d'exemple au lieu de l'API.
        profileService = ProfileService(apiClient: apiClient, keychain: keychain, sessionStore: sessionStore)
        mealService = MealService(apiClient: apiClient, sessionStore: sessionStore)
        foodService = FoodService(apiClient: apiClient, sessionStore: sessionStore)
        favoriteMealService = FavoriteMealService(apiClient: apiClient, sessionStore: sessionStore)
        activityService = ActivityService(apiClient: apiClient, sessionStore: sessionStore)
        activityGoalService = ActivityGoalService(apiClient: apiClient, sessionStore: sessionStore)
        calorieGoalService = CalorieGoalService(apiClient: apiClient, sessionStore: sessionStore)
        healthProfileService = HealthProfileService(apiClient: apiClient, sessionStore: sessionStore)
        weighInService = WeighInService(apiClient: apiClient, sessionStore: sessionStore)
        reminderSettingsService = ReminderSettingsService(apiClient: apiClient, sessionStore: sessionStore)
        self.healthKit = healthKit
        self.healthConsentService = healthConsentService
        dashboardService = DashboardService(apiClient: apiClient, sessionStore: sessionStore)
        historyService = HistoryService(apiClient: apiClient, sessionStore: sessionStore)
        _healthImportStore = State(initialValue: HealthImportStore(importer: HealthImporter(
            healthKit: healthKit,
            importService: HealthImportService(apiClient: apiClient, sessionStore: sessionStore),
            consentService: healthConsentService
        )))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if sessionStore.isRestoring {
                    LaunchView()
                } else if let error = sessionStore.restoreError {
                    LaunchFailedView(error: error) {
                        Task { await sessionStore.restoreSession() }
                    }
                } else if sessionStore.needsConsent {
                    ConsentScreen()
                } else if sessionStore.isQuestionnairePending {
                    OnboardingQuestionnaireScreen()
                } else if sessionStore.isLoggedIn || sessionStore.isGuest {
                    ContentView()
                } else {
                    // Un nouvel écran d'arrivée (déconnexion, 401, fin de visite) repart d'une pile neuve.
                    AuthFlowView(entry: sessionStore.authEntry)
                        .id(sessionStore.authEntry)
                }
            }
            .tint(.accentColor)
            .environment(sessionStore)
            .environment(healthImportStore)
            .environment(\.profileService, profileService)
            .environment(\.mealService, mealService)
            .environment(\.foodService, foodService)
            .environment(\.favoriteMealService, favoriteMealService)
            .environment(\.activityService, activityService)
            .environment(\.activityGoalService, activityGoalService)
            .environment(\.calorieGoalService, calorieGoalService)
            .environment(\.healthProfileService, healthProfileService)
            .environment(\.weighInService, weighInService)
            .environment(\.reminderSettingsService, reminderSettingsService)
            .environment(\.healthConsentService, healthConsentService)
            .environment(\.dashboardService, dashboardService)
            .environment(\.historyService, historyService)
            .environment(\.healthKit, healthKit)
            .environment(\.notifications, notifications)
            .task {
                await sessionStore.restoreSession(trustStoredToken: purgeTokenAfterInstall())
                #if DEBUG
                if CommandLine.arguments.contains(UITestLaunchArgument.guestTour) {
                    sessionStore.startGuestTour()
                }
                #endif
            }
            // Retour depuis l'arrière-plan : le profil est relu (compte supprimé, bloqué), puis Santé est importé.
            // L'onglet affiché se relit lui-même (ContentView).
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background:
                    cameFromBackground = true
                case .active where cameFromBackground:
                    cameFromBackground = false
                    Task {
                        await sessionStore.refresh()
                        guard !sessionStore.isQuestionnairePending else { return }
                        await healthImportStore.importAutomatically(session: sessionStore)
                    }
                default:
                    break
                }
            }
            // Hors session : plus aucun rappel programmé (déconnexion, compte supprimé, session expirée).
            .onChange(of: sessionStore.isLoggedIn) { _, isLoggedIn in
                if !isLoggedIn {
                    Task { await notifications.cancelAll() }
                }
            }
        }
    }

    // Sur iPhone, une entrée du Trousseau survit à la suppression de l'app : au premier lancement après une
    // installation, on efface le jeton laissé par l'installation précédente. Renvoie faux si la purge a échoué :
    // le jeton trouvé ne sera pas utilisé.
    private func purgeTokenAfterInstall() -> Bool {
        #if DEBUG
        // Tests d'interface : départ sans session, sur l'accueil ou dans la visite.
        let arguments = CommandLine.arguments
        if arguments.contains(UITestLaunchArgument.resetSession) || arguments.contains(UITestLaunchArgument.guestTour) {
            try? keychain.deleteToken()
        }
        #endif
        do {
            try FirstLaunchTokenPurge.run(defaults: .standard, keychain: keychain)
            return true
        } catch {
            return false
        }
    }
}

#if DEBUG
// Arguments de lancement réservés aux tests d'interface et aux captures, absents du build Release.
enum UITestLaunchArgument {
    // Efface le jeton au démarrage : l'app part sans session (accueil).
    static let resetSession = "-ZakFitUITestsResetSession"
    // Efface le jeton et ouvre la visite sans compte : les onglets sur les données d'exemple, sans API.
    static let guestTour = "-ZakFitUITestsGuestTour"
}
#endif
