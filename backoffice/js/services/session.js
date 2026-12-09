// Session de l'administrateur : jeton dans sessionStorage, effacé à la fermeture de l'onglet.
// Chargé dans le <head> : une page marquée data-protegee vérifie la session avant d'afficher quoi que ce soit.

const CLE_JETON = 'zakfit.jeton';
const CLE_EXPIRATION = 'zakfit.expiration';
const CLE_ADMIN = 'zakfit.admin';
const CLE_MESSAGE = 'zakfit.messageConnexion';
const MESSAGE_SESSION_EXPIREE = 'Session expirée. Reconnectez-vous.';

function getToken() {
  return sessionStorage.getItem(CLE_JETON);
}

// Jeton présent et pas encore expiré (expiresAt de la réponse de connexion)
function sessionValide(maintenant = Date.now()) {
  const jeton = sessionStorage.getItem(CLE_JETON);
  const expiration = Date.parse(sessionStorage.getItem(CLE_EXPIRATION) || '');
  return Boolean(jeton) && Number.isFinite(expiration) && expiration > maintenant;
}

// Garde le jeton d'un administrateur, avec son identifiant et son nom pour le menu (rien d'autre)
function ouvrirSession(reponse) {
  sessionStorage.setItem(CLE_JETON, reponse.token);
  sessionStorage.setItem(CLE_EXPIRATION, reponse.expiresAt);
  sessionStorage.setItem(CLE_ADMIN, JSON.stringify({
    id: reponse.user.id,
    firstName: reponse.user.firstName,
    lastName: reponse.user.lastName
  }));
}

function fermerSession() {
  sessionStorage.removeItem(CLE_JETON);
  sessionStorage.removeItem(CLE_EXPIRATION);
  sessionStorage.removeItem(CLE_ADMIN);
}

// Administrateur connecté : { id, firstName, lastName }, ou null
function adminConnecte() {
  try {
    return JSON.parse(sessionStorage.getItem(CLE_ADMIN) || 'null');
  } catch (erreur) {
    return null;
  }
}

// Message à montrer sur la page de connexion (session expirée, compte refusé…), lu une seule fois
function lireMessageConnexion() {
  const message = sessionStorage.getItem(CLE_MESSAGE);
  sessionStorage.removeItem(CLE_MESSAGE);
  return message;
}

// Efface le jeton et retourne à la connexion, avec un message facultatif
function deconnecter(message) {
  fermerSession();
  if (message) sessionStorage.setItem(CLE_MESSAGE, message);
  window.location.replace('Connexion.html');
}

// Garde des pages protégées : sans session valide, retour à la connexion
function verifierConnexion() {
  if (sessionValide()) {
    document.documentElement.setAttribute('data-session-ok', '');
    return true;
  }
  deconnecter(getToken() ? MESSAGE_SESSION_EXPIREE : null);
  return false;
}

if (typeof document !== 'undefined' && document.documentElement.hasAttribute('data-protegee')) {
  verifierConnexion();
}

if (typeof module !== 'undefined') {
  module.exports = { getToken, sessionValide, ouvrirSession, fermerSession, adminConnecte, lireMessageConnexion };
}
