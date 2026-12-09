import Foundation
import Observation

// Raison d'un retour forcé à la connexion, affichée en bandeau sur l'écran de connexion.
enum SessionNotice: Hashable, Sendable {
    // 401 d'une route protégée : jeton expiré, invalide ou compte supprimé.
    case sessionExpired
    // 403 d'une route protégée : compte bloqué ou suspendu, avec le texte de l'API.
    case accountRestricted(reason: String?)

    var error: AppError {
        switch self {
        case .sessionExpired: .unauthorized
        case .accountRestricted(let reason): .forbidden(reason: reason)
        }
    }
}

// Premier écran du parcours d'authentification.
enum AuthEntry: Hashable, Sendable {
    case welcome
    case logIn(notice: SessionNotice?)
    // Inscription, depuis l'invitation de la visite sans compte ; le retour mène à l'accueil.
    case signUp
}

// Numéro de la session courante, changé à chaque connexion et à chaque déconnexion.
// Un résultat obtenu sous un autre numéro appartient à une session close : il est ignoré.
struct SessionGeneration: Equatable, Sendable {
    fileprivate let value: Int
}

enum SessionState: Equatable, Sendable {
    case launching
    // Le profil n'a pas pu être vérifié au lancement (réseau, serveur) : l'écran propose de réessayer.
    case launchFailed(AppError)
    case signedOut(AuthEntry)
    case needsConsent(UserProfile)
    case signedIn(UserProfile)
    // Visite sans compte (cas « Découvrir l'app ») : les onglets sur des données d'exemple, sans jeton ni API.
    // Les écrans de la visite ont leur propre environnement (AppEnvironment.guestTour), créé par RootView.
    case guestTour
}

// Session de l'app. Le profil reste en mémoire ; seul le jeton est gardé, par le TokenStore.
@MainActor
@Observable
final class SessionStore {
    private(set) var state: SessionState = .launching
    private(set) var logOutError: AppError?
    // Lot Profil : le questionnaire (20:208 à 22:431) suit le consentement accordé. Gardé en mémoire seulement :
    // ensuite, la carte « Ton objectif » de l'onglet Objectifs le propose tant qu'aucun objectif n'est défini.
    private(set) var isQuestionnairePending = false
    @ObservationIgnored private(set) var generation = SessionGeneration(value: 0)

    @ObservationIgnored private let tokenStore: any TokenStore
    @ObservationIgnored private let authRepository: any AuthRepository
    @ObservationIgnored private let profileRepository: any ProfileRepository
    @ObservationIgnored private let onTokenSaved: @MainActor () -> Void
    @ObservationIgnored private var hasStartedRestore = false
    @ObservationIgnored private var refreshingGeneration: SessionGeneration?

    // `onTokenSaved` est appelé après une connexion réussie, donc après l'écriture du jeton
    // (l'app y marque la purge du premier lancement comme faite).
    init(
        tokenStore: any TokenStore,
        authRepository: any AuthRepository,
        profileRepository: any ProfileRepository,
        initialState: SessionState = .launching,
        onTokenSaved: @escaping @MainActor () -> Void = {}
    ) {
        self.tokenStore = tokenStore
        self.authRepository = authRepository
        self.profileRepository = profileRepository
        self.state = initialState
        self.onTokenSaved = onTokenSaved
    }

    // Au lancement, après la purge du premier lancement. Si la purge a échoué, le jeton
    // trouvé peut venir d'une installation précédente : on ne s'en sert pas.
    func restore(trustStoredToken: Bool = true) async {
        guard !hasStartedRestore, state == .launching else { return }
        hasStartedRestore = true

        guard trustStoredToken else {
            state = .signedOut(.welcome)
            return
        }
        let token: String?
        do {
            token = try tokenStore.readToken()
        } catch {
            state = .signedOut(.welcome)
            return
        }
        guard token != nil else {
            state = .signedOut(.welcome)
            return
        }
        await loadProfile()
    }

    func retryRestore() async {
        guard case .launchFailed = state else { return }
        state = .launching
        await loadProfile()
    }

    func didLogIn(_ profile: UserProfile) {
        startNewGeneration()
        logOutError = nil
        state = Self.destination(for: profile)
        isQuestionnairePending = false
        onTokenSaved()
    }

    // « J'accepte » (consentement enregistré), « Continuer sans » ou « Plus tard ».
    // Le choix n'est gardé qu'en mémoire (contrat, amendement du 07/12) : au relancement,
    // le consentement revient tant que les deux drapeaux du profil sont faux.
    func finishConsent(granted: Bool, from generation: SessionGeneration) {
        guard generation == self.generation, case .needsConsent(let profile) = state else { return }
        state = .signedIn(granted ? profile.withHealthConsent() : profile)
        isQuestionnairePending = granted
    }

    // Fin du questionnaire : « C'est parti » ou « Plus tard ». Le questionnaire reste accessible depuis Objectifs.
    func finishQuestionnaire(from generation: SessionGeneration) {
        guard generation == self.generation else { return }
        isQuestionnairePending = false
    }

    // Profil changé par un écran (compte, fuseau, consentement retiré, objectif défini). Ignoré s'il vient
    // d'une session close ou d'un autre compte.
    func updateProfile(_ profile: UserProfile, from generation: SessionGeneration) {
        guard generation == self.generation, case .signedIn(let current) = state, current.id == profile.id else { return }
        state = .signedIn(profile)
    }

    // Compte supprimé (204) : le jeton est effacé et l'app revient à l'accueil (RG43).
    func didDeleteAccount(from generation: SessionGeneration) {
        guard generation == self.generation else { return }
        // Le jeton ne vaut plus rien côté serveur : un échec d'effacement local sera rattrapé par le 401 suivant.
        try? authRepository.logOut()
        startNewGeneration()
        logOutError = nil
        isQuestionnairePending = false
        state = .signedOut(.welcome)
    }

    // Un 401 ou un 403 « compte » reçu par un écran : retour à la connexion avec le message.
    // Le jeton a déjà été effacé par l'APIClient. `generation` est celle lue avant la requête :
    // l'erreur d'une session close est ignorée. Renvoie true si l'erreur a mis fin à la session.
    @discardableResult
    func handle(_ error: AppError, from generation: SessionGeneration) -> Bool {
        guard generation == self.generation else { return false }
        switch state {
        case .signedIn, .needsConsent:
            return endSessionIfNeeded(error)
        case .launching, .launchFailed, .signedOut, .guestTour:
            return false
        }
    }

    // Déconnexion sans confirmation (RG08) : efface le jeton, pas de route serveur.
    func logOut() {
        do {
            try authRepository.logOut()
            startNewGeneration()
            logOutError = nil
            isQuestionnairePending = false
            state = .signedOut(.logIn(notice: nil))
        } catch {
            logOutError = (error as? AppError) ?? .secureStorage
        }
    }

    // « Découvrir l'app sans compte » sur l'accueil. Le jeton n'est ni lu ni écrit.
    func startGuestTour() {
        guard case .signedOut = state else { return }
        startNewGeneration()
        logOutError = nil
        isQuestionnairePending = false
        state = .guestTour
    }

    // Fin de la visite : « Quitter la visite » (accueil) ou « Créer un compte » (inscription).
    // Rien n'en reste : l'environnement d'exemple est jeté par RootView, et aucun jeton n'a été écrit.
    func endGuestTour(to entry: AuthEntry) {
        guard state == .guestTour else { return }
        startNewGeneration()
        state = .signedOut(entry)
    }

    // Au retour au premier plan : vérifie que la session vaut toujours (compte supprimé, bloqué).
    func refresh() async {
        let generation = self.generation
        guard refreshingGeneration != generation else { return }
        switch state {
        case .signedIn, .needsConsent: break
        default: return
        }
        refreshingGeneration = generation
        defer {
            if refreshingGeneration == generation { refreshingGeneration = nil }
        }
        do {
            let profile = try await profileRepository.fetchProfile()
            // Réponse d'une session close (déconnexion, autre compte) : ignorée.
            guard generation == self.generation else { return }
            switch state {
            case .signedIn: state = .signedIn(profile)
            case .needsConsent: state = .needsConsent(profile)
            default: break
            }
        } catch let error as AppError {
            // Réseau ou serveur indisponible : la session reste ouverte.
            handle(error, from: generation)
        } catch {}
    }

    private func loadProfile() async {
        let generation = self.generation
        do {
            let profile = try await profileRepository.fetchProfile()
            guard generation == self.generation else { return }
            state = Self.destination(for: profile)
        } catch let error as AppError {
            guard generation == self.generation else { return }
            if !endSessionIfNeeded(error) {
                state = .launchFailed(error)
            }
        } catch {
            guard generation == self.generation else { return }
            state = .launchFailed(.network)
        }
    }

    private func startNewGeneration() {
        generation = SessionGeneration(value: generation.value + 1)
    }

    private func endSessionIfNeeded(_ error: AppError) -> Bool {
        switch error {
        case .unauthorized:
            isQuestionnairePending = false
            startNewGeneration()
            state = .signedOut(.logIn(notice: .sessionExpired))
            return true
        case .forbidden(let reason):
            isQuestionnairePending = false
            startNewGeneration()
            state = .signedOut(.logIn(notice: .accountRestricted(reason: reason)))
            return true
        default:
            return false
        }
    }

    // Nouveau compte ou questionnaire jamais commencé : on passe par le consentement.
    static func destination(for profile: UserProfile) -> SessionState {
        if !profile.healthConsentActive && !profile.calorieGoalDefined {
            .needsConsent(profile)
        } else {
            .signedIn(profile)
        }
    }
}

private extension UserProfile {
    func withHealthConsent() -> UserProfile {
        UserProfile(
            id: id,
            firstName: firstName,
            lastName: lastName,
            email: email,
            role: role,
            status: status,
            timeZone: timeZone,
            healthConsentActive: true,
            calorieGoalDefined: calorieGoalDefined
        )
    }
}
