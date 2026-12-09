import Foundation

// Erreur typée de l'app. Le message vient du catalogue, jamais de l'API (décision 4),
// sauf pour le 403 « compte bloqué ou suspendu » : son `reason` porte la date de fin d'un blocage.
enum AppError: Error, Equatable, Sendable {
    case network
    // 401 d'une route protégée : la session a expiré, le jeton est effacé.
    case unauthorized
    // 401 de POST /auth/login : email ou mot de passe faux (RG04), la session n'est pas touchée.
    case invalidCredentials
    // 403 : compte bloqué ou suspendu (RG06). `reason` est le texte français de l'API,
    // gardé seulement si la réponse porte le code account_blocked ou account_suspended (voir APIClient.forbiddenError).
    case forbidden(reason: String?)
    // 403 métier : l'action est refusée, la session continue (aliment de base sur /appios/foods).
    case actionDenied
    case notFound
    case conflict(reason: ConflictReason)
    // 400 : `reason` est le texte de l'API, gardé pour le diagnostic et jamais affiché.
    case validation(reason: String?)
    case tooManyRequests
    // 5xx, statut inattendu ou réponse illisible.
    case server
    // Le Trousseau a refusé de lire ou d'écrire le jeton.
    case secureStorage

    var message: LocalizedStringResource {
        switch self {
        case .network:
            LocalizedStringResource("Connexion impossible. Vérifie ton réseau et réessaie.", comment: "Erreur : l'API ne répond pas (réseau coupé, serveur arrêté).")
        case .unauthorized:
            LocalizedStringResource("Session expirée. Reconnecte-toi.", comment: "Erreur : le jeton a expiré ou n'est plus valable, retour à la connexion.")
        case .invalidCredentials:
            LocalizedStringResource("Email ou mot de passe incorrect", comment: "Bandeau d'erreur de la connexion (RG04), sans point final comme dans la maquette.")
        case .forbidden(let reason):
            if let reason, !reason.isEmpty {
                LocalizedStringResource("\(reason)", comment: "Message de l'API pour un compte bloqué ou suspendu, affiché tel quel. Il est en français et peut porter une date.")
            } else {
                LocalizedStringResource("Ton compte n'a plus accès à ZakFit pour le moment.", comment: "Erreur : compte bloqué ou suspendu, sans message de l'API.")
            }
        case .actionDenied:
            LocalizedStringResource("Tu ne peux pas faire cette action.", comment: "Erreur 403 métier : l'action est refusée, la session continue (par exemple, modifier un aliment de base).")
        case .notFound:
            LocalizedStringResource("Élément introuvable.", comment: "Erreur 404 : la ressource demandée n'existe pas.")
        case .conflict(let reason):
            reason.message
        case .validation:
            LocalizedStringResource("Certaines informations ne sont pas valides. Vérifie-les et réessaie.", comment: "Erreur 400 : l'API a refusé les données envoyées.")
        case .tooManyRequests:
            LocalizedStringResource("Trop de tentatives. Réessaie plus tard.", comment: "Erreur 429 : trop de requêtes en peu de temps.")
        case .server:
            LocalizedStringResource("Le serveur rencontre un problème. Réessaie plus tard.", comment: "Erreur 5xx ou réponse illisible du serveur.")
        case .secureStorage:
            LocalizedStringResource("Impossible d'accéder à la session enregistrée sur cet appareil.", comment: "Erreur : le Trousseau a refusé de lire ou d'écrire le jeton de connexion.")
        }
    }
}

// Sens d'un 409, déduit de la route appelée et non du texte de l'API.
enum ConflictReason: Equatable, Sendable {
    case emailTaken
    case healthConsentAlreadyActive
    // POST ou PUT d'un repas : un aliment de la liste est archivé (RG22).
    case archivedFood
    // POST ou PATCH d'un favori : l'utilisateur a déjà un favori de ce nom (RG27). Sens par défaut de ces routes.
    case favoriteNameTaken
    // POST ou PATCH d'un favori : une ligne porte un aliment archivé depuis l'affichage (RG22).
    // Seul le texte de l'API le distingue du nom pris : voir APIClient.conflictReason.
    case favoriteArchivedFood
    // POST ou PATCH d'une séance : le type d'activité est archivé (RG29).
    case archivedActivityType
    // Route de données de santé (import Santé compris) sans consentement actif (RG10). Sert aussi quand l'app le constate avant l'envoi.
    case healthConsentRequired
    // POST d'une pesée : une pesée existe déjà ce jour-là, le remplacement n'était pas confirmé (RG39).
    case weighInDayTaken
    // PUT de l'objectif calculé : consentement, profil complet et une pesée sont nécessaires (RG34).
    case computedGoalUnavailable
    // POST d'un objectif d'activité : un objectif en cours existe pour ce trio (RG37).
    case activityGoalAlreadyCurrent
    // Retrait du consentement alors qu'aucun n'est actif.
    case noActiveHealthConsent
    case other

    var message: LocalizedStringResource {
        switch self {
        case .emailTaken:
            LocalizedStringResource("Cet email est déjà utilisé", comment: "Erreur sous le champ email de l'inscription (409), sans point final.")
        case .healthConsentAlreadyActive:
            LocalizedStringResource("Ton consentement santé est déjà enregistré.", comment: "Erreur 409 : un consentement santé est déjà actif.")
        case .archivedFood:
            LocalizedStringResource("Un aliment de ce repas a été archivé : il ne s'ajoute plus. Retire-le pour enregistrer.", comment: "Erreur 409 : un aliment du repas est archivé (RG22) et ne peut plus être ajouté.")
        case .favoriteNameTaken:
            LocalizedStringResource("Tu as déjà un favori de ce nom.", comment: "Erreur 409 : le nom du favori est déjà pris (RG27).")
        case .favoriteArchivedFood:
            LocalizedStringResource("Un aliment de ce repas a été archivé entre-temps : il ne peut plus entrer dans un favori. Annule, tire l'écran Repas vers le bas pour le mettre à jour, puis enregistre de nouveau le favori.", comment: "Erreur 409 d'un favori : un aliment du repas a été archivé depuis l'affichage de la journée (RG22). Dit quoi faire : recharger la journée, puis réessayer.")
        case .archivedActivityType:
            LocalizedStringResource("Ce type d'activité est archivé : choisis-en un autre.", comment: "Erreur 409 : le type d'activité de la séance est archivé (RG29).")
        case .weighInDayTaken:
            LocalizedStringResource("Tu as déjà une pesée ce jour-là.", comment: "Erreur 409 : une pesée existe déjà ce jour-là (RG39).")
        case .healthConsentRequired:
            LocalizedStringResource("Cette action demande ton accord pour les données de santé.", comment: "Erreur 409 : consentement santé nécessaire (RG10).")
        case .computedGoalUnavailable:
            LocalizedStringResource("Le calcul demande ton accord santé, un profil complet et une pesée.", comment: "Erreur 409 : l'objectif calculé n'est pas possible (RG34).")
        case .activityGoalAlreadyCurrent:
            LocalizedStringResource("Tu as déjà un objectif en cours pour cette mesure et cette période.", comment: "Erreur 409 : un objectif d'activité en cours existe déjà (RG37).")
        case .noActiveHealthConsent:
            LocalizedStringResource("Ton accord santé est déjà retiré.", comment: "Erreur 409 : aucun consentement santé actif à retirer.")
        case .other:
            LocalizedStringResource("Cette action n'est pas possible pour le moment.", comment: "Erreur 409 générique : l'état du compte ne permet pas l'action.")
        }
    }
}
