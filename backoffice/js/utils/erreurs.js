// Lecture des erreurs de l'API (format de Vapor : { error, reason, code?, blockedUntil? }).
// Sans DOM : testé par tests/erreurs.test.js.

// Codes des 403 d'accès : compte bloqué, suspendu, ou rôle insuffisant (RG06, RG44)
const CODES_ACCES = ['account_blocked', 'account_suspended', 'admin_only'];

const MESSAGE_RESEAU = "Impossible de joindre le serveur. Vérifiez que l'API est lancée.";
const MESSAGE_SESSION = 'Session expirée. Reconnectez-vous.';

// Transforme un statut HTTP et le corps reçu en erreur lisible.
// statut 0 : la requête n'a pas abouti (réseau, CORS).
function lireErreur(statut, corps) {
  const raison = corps && typeof corps.reason === 'string' && corps.reason.trim() !== '' ? corps.reason : null;
  const code = corps && typeof corps.code === 'string' ? corps.code : null;

  if (statut === 0) {
    return { statut, code: null, message: MESSAGE_RESEAU, reseau: true, renvoieALaConnexion: false };
  }
  if (statut === 401) {
    return { statut, code, message: raison || MESSAGE_SESSION, reseau: false, renvoieALaConnexion: true };
  }
  // Seuls les 403 de compte renvoient à la connexion : on lit le code, jamais le texte
  const acces = statut === 403 && CODES_ACCES.includes(code);
  return {
    statut,
    code,
    message: raison || `Erreur ${statut} : la demande n'a pas abouti.`,
    reseau: false,
    renvoieALaConnexion: acces
  };
}

// Erreur levée par appelApi, avec le détail lu par lireErreur
class ErreurApi extends Error {
  constructor(detail) {
    super(detail.message);
    this.name = 'ErreurApi';
    this.statut = detail.statut;
    this.code = detail.code;
    this.reseau = detail.reseau;
  }
}

if (typeof module !== 'undefined') {
  module.exports = { CODES_ACCES, MESSAGE_RESEAU, MESSAGE_SESSION, lireErreur, ErreurApi };
}
