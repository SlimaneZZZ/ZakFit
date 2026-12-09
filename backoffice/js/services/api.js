// Appels à l'API : en-têtes, JSON, lecture des erreurs. Un 401, ou un 403 de compte, renvoie à la connexion.
// Dépend de config.js, session.js et utils/erreurs.js.

// chemin : '/backoffice/users?page=1'. options : { methode, corps, publique }.
// Renvoie le JSON reçu (null pour un 204), ou lève une ErreurApi.
async function appelApi(chemin, { methode = 'GET', corps, publique = false } = {}) {
  const enTetes = { Accept: 'application/json' };
  if (!publique) enTetes.Authorization = `Bearer ${getToken()}`;
  if (corps !== undefined) enTetes['Content-Type'] = 'application/json';

  let reponse;
  try {
    reponse = await fetch(API_BASE + chemin, {
      method: methode,
      headers: enTetes,
      body: corps === undefined ? undefined : JSON.stringify(corps)
    });
  } catch (erreur) {
    // Réseau coupé, API arrêtée ou origine refusée par le CORS
    throw new ErreurApi(lireErreur(0, null));
  }

  if (reponse.status === 204) return null;
  let donnees = null;
  try {
    donnees = await reponse.json();
  } catch (erreur) {
    donnees = null;
  }
  if (reponse.ok) return donnees;

  const detail = lireErreur(reponse.status, donnees);
  if (!publique && detail.renvoieALaConnexion) {
    deconnecter(detail.message);
    // La page change : la promesse reste en attente pour ne rien afficher de plus
    return new Promise(() => {});
  }
  throw new ErreurApi(detail);
}
