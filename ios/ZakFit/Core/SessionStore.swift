import Foundation
import Observation

// Premier écran sans session : l'accueil, la connexion (après une déconnexion, un 401 ou un 403, avec l'erreur
// à afficher en bandeau), ou l'inscription (depuis l'alerte de la visite).
enum AuthEntry: Hashable {
    case welcome
    case logIn(notice: AppError?)
    case signUp
}

// Session de l'app. Le profil reste en mémoire ; seul le jeton est gardé, dans le Trousseau.
@MainActor
@Observable
final class SessionStore {

    // Profil du compte connecté, ou profil d'exemple pendant la visite.
    private(set) var user: UserProfile?
    private(set) var isRestoring = true
    // Visite sans compte (« Découvrir l'app ») : les Services lisent les données d'exemple et n'écrivent rien.
    private(set) var isGuest = false
    // Le profil n'a pas pu être vérifié au lancement (API arrêtée, réseau coupé) : l'écran propose de réessayer.
    private(set) var restoreError: AppError?
    private(set) var authEntry: AuthEntry = .welcome
    // Compte neuf : consentement santé, puis questionnaire. Gardés en mémoire seulement : au relancement,
    // le consentement revient tant que les deux drapeaux du profil sont faux.
    private(set) var needsConsent = false
    private(set) var isQuestionnairePending = false
    // Le Trousseau a refusé d'effacer le jeton : la session reste ouverte et Objectifs affiche l'erreur.
    private(set) var logOutError: AppError?
    // Alerte « Créer un compte », ouverte par une écriture pendant la visite.
    var showSignUpAlert = false

    // Un vrai compte : faux pendant la visite.
    var isLoggedIn: Bool {
        user != nil && !isGuest
    }

    private let service: AuthService
    private let keychain: KeychainService

    init(service: AuthService, keychain: KeychainService) {
        self.service = service
        self.keychain = keychain
    }

    // MARK: Restaurer la session au lancement de l'app (et « Réessayer »)

    // Si la purge du premier lancement a échoué, le jeton trouvé peut venir d'une installation précédente :
    // on ne s'en sert pas.
    func restoreSession(trustStoredToken: Bool = true) async {
        isRestoring = true
        restoreError = nil
        defer { isRestoring = false }
        guard trustStoredToken, (try? keychain.readToken()) != nil else { return }
        do {
            open(try await service.profile())
        } catch AppError.unauthorized {
            logout(notice: .unauthorized)
        } catch AppError.forbidden(let reason) {
            logout(notice: .forbidden(reason: reason))
        } catch let error as AppError {
            restoreError = error
        } catch {
            restoreError = .network
        }
    }

    // MARK: Connexion, inscription, déconnexion

    func login(email: String, password: String) async throws {
        let profile = try await service.logIn(email: email, password: password)
        logOutError = nil
        isQuestionnairePending = false
        open(profile)
        // Le nouveau jeton remplace celui d'avant : la purge du premier lancement n'a plus lieu d'être.
        FirstLaunchTokenPurge.markDone(defaults: .standard)
    }

    // 201 sans jeton (US01) : l'écran passe ensuite à la connexion.
    func register(firstName: String, lastName: String, email: String, password: String, passwordConfirmation: String) async throws {
        _ = try await service.register(
            firstName: firstName,
            lastName: lastName,
            email: email,
            password: password,
            passwordConfirmation: passwordConfirmation
        )
    }

    // Déconnexion sans confirmation (RG08) : efface le jeton, pas de route serveur.
    // Après un 401 ou un 403, `notice` dit pourquoi sur l'écran de connexion.
    func logout(notice: AppError? = nil) {
        do {
            try service.logOut()
        } catch {
            // Bouton « Se déconnecter » : la session reste ouverte et l'écran affiche l'erreur.
            // Après un 401, le jeton ne vaut déjà plus rien côté serveur : on ferme quand même.
            guard notice != nil else {
                logOutError = (error as? AppError) ?? .secureStorage
                return
            }
        }
        close(to: .logIn(notice: notice))
    }

    // Compte supprimé (204) : retour à l'accueil (RG43). Un échec d'effacement local sera rattrapé par le 401 suivant.
    func didDeleteAccount() {
        try? service.logOut()
        close(to: .welcome)
    }

    // Un 401 ou un 403 « compte » ferme la session et renvoie à la connexion avec le message.
    // Renvoie true si l'erreur a fermé la session : l'écran n'a alors rien à afficher.
    @discardableResult
    func handle(_ error: AppError) -> Bool {
        guard isLoggedIn else { return false }
        switch error {
        case .unauthorized, .forbidden:
            logout(notice: error)
            return true
        default:
            return false
        }
    }

    // Au retour au premier plan : vérifie que la session vaut toujours (compte supprimé, bloqué).
    func refresh() async {
        guard isLoggedIn else { return }
        do {
            updateProfile(try await service.profile())
        } catch let error as AppError {
            // Réseau ou serveur indisponible : la session reste ouverte.
            handle(error)
        } catch {}
    }

    // Profil changé par un écran (compte, fuseau, consentement retiré, objectif défini).
    // Une réponse arrivée après une déconnexion, ou pour un autre compte, ne rouvre rien.
    func updateProfile(_ profile: UserProfile) {
        guard user?.id == profile.id else { return }
        user = profile
    }

    // MARK: Compte neuf : consentement et questionnaire

    // « J'accepte » (consentement enregistré), « Continuer sans » ou « Plus tard ».
    func finishConsent(granted: Bool) {
        guard needsConsent, let user else { return }
        needsConsent = false
        if granted {
            self.user = user.replacing(healthConsentActive: true)
        }
        isQuestionnairePending = granted
    }

    // Fin du questionnaire : « C'est parti » ou « Plus tard ». Il reste accessible depuis Objectifs.
    func finishQuestionnaire() {
        isQuestionnairePending = false
    }

    // MARK: Visite sans compte

    // « Découvrir l'app sans compte » sur l'accueil. Le jeton n'est ni lu ni écrit.
    func startGuestTour() {
        guard user == nil else { return }
        isGuest = true
        user = SampleData.profile(timeZone: .current)
    }

    // Avant une écriture demandée par un écran : vrai pour un vrai compte.
    // Pendant la visite, rien n'est écrit : l'alerte « Créer un compte » s'ouvre et la réponse est fausse.
    func canWrite() -> Bool {
        if isGuest { showSignUpAlert = true }
        return !isGuest
    }

    // « Quitter la visite » (accueil) ou « Créer un compte » de l'alerte (inscription). Rien n'en reste.
    func leaveGuestTour(toSignUp: Bool = false) {
        guard isGuest else { return }
        isGuest = false
        showSignUpAlert = false
        close(to: toSignUp ? .signUp : .welcome)
    }

    // MARK: Outils

    // Nouveau compte ou questionnaire jamais commencé : on passe par le consentement.
    private func open(_ profile: UserProfile) {
        user = profile
        needsConsent = !profile.healthConsentActive && !profile.calorieGoalDefined
    }

    private func close(to entry: AuthEntry) {
        user = nil
        needsConsent = false
        isQuestionnairePending = false
        logOutError = nil
        authEntry = entry
    }
}

#if DEBUG
extension SessionStore {
    // Session des aperçus SwiftUI : la visite, sur les données d'exemple. Ni réseau ni Trousseau.
    static func preview() -> SessionStore {
        let store = SessionStore(service: AuthService(apiClient: .preview, keychain: .preview), keychain: .preview)
        store.startGuestTour()
        return store
    }
}
#endif
