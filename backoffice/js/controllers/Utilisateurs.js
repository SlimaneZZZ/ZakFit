// Utilisateurs (UC31 à UC33) : liste paginée, recherche, filtres et tri ; bloquer, suspendre, réactiver, supprimer.
// Aucune donnée de santé n'est demandée ni affichée (RG45). Les refus de l'API (409) s'affichent tels quels.

const COLONNES_UTILISATEURS = 8;
const etatUtilisateurs = { page: 1 };
let numeroRequeteUtilisateurs = 0;

document.addEventListener('DOMContentLoaded', () => {
  const formulaire = document.getElementById('filtres');
  formulaire.addEventListener('submit', evenement => {
    evenement.preventDefault();
    rechargerUtilisateurs();
  });
  formulaire.addEventListener('change', evenement => {
    if (evenement.target.name !== 'search') rechargerUtilisateurs();
  });
  formulaire.addEventListener('reset', () => setTimeout(rechargerUtilisateurs, 0));
  document.getElementById('filtre-recherche').addEventListener('input', differer(rechargerUtilisateurs));
  chargerUtilisateurs();
});

// Valeur d'un champ du formulaire de filtres (par son nom)
function valeurFiltre(nom) {
  return document.getElementById('filtres').elements.namedItem(nom).value;
}

function lireFiltresUtilisateurs() {
  return {
    search: valeurFiltre('search').trim(),
    status: valeurFiltre('status'),
    role: valeurFiltre('role'),
    goalReached: valeurFiltre('goalReached'),
    sort: valeurFiltre('sort'),
    order: valeurFiltre('order'),
    registeredFrom: valeurFiltre('registeredFrom'),
    registeredTo: valeurFiltre('registeredTo'),
    minActivities: valeurFiltre('minActivities'),
    maxActivities: valeurFiltre('maxActivities')
  };
}

function rechargerUtilisateurs() {
  etatUtilisateurs.page = 1;
  chargerUtilisateurs();
}

// GET /backoffice/users
async function chargerUtilisateurs() {
  const tbody = document.getElementById('lignes');
  const pagination = document.getElementById('pagination');
  const filtres = lireFiltresUtilisateurs();

  // Contrôles des filtres alignés sur l'API : rien n'est envoyé s'ils sont faux
  const erreurs = [
    ...validerRecherche(filtres.search, 100),
    ...validerPlage(filtres.registeredFrom, filtres.registeredTo),
    ...validerBornesActivites(lireEntier(filtres.minActivities), lireEntier(filtres.maxActivities))
  ];
  document.getElementById('aide-filtres').textContent = erreurs.map(erreur => erreur.message).join(' ');
  if (erreurs.length > 0) return;

  const numero = ++numeroRequeteUtilisateurs;
  ligneEtat(tbody, COLONNES_UTILISATEURS, 'chargement', 'Chargement des utilisateurs…');
  desactiverPagination(pagination);
  try {
    const page = await appelApi(cheminUtilisateurs(filtres, etatUtilisateurs.page));
    if (numero !== numeroRequeteUtilisateurs) return;
    // Page devenue vide (après une suppression) : retour à la dernière page
    if (page.items.length === 0 && page.metadata.total > 0 && etatUtilisateurs.page > 1) {
      etatUtilisateurs.page = dernierePage(page.metadata);
      chargerUtilisateurs();
      return;
    }
    afficherUtilisateurs(page);
  } catch (erreur) {
    if (numero !== numeroRequeteUtilisateurs) return;
    ligneEtat(tbody, COLONNES_UTILISATEURS, 'erreur', erreur.message, chargerUtilisateurs);
    pagination.replaceChildren();
  }
}

function afficherUtilisateurs(page) {
  const tbody = document.getElementById('lignes');
  const total = page.metadata.total;
  document.getElementById('compte-total').textContent = `${total} ${total > 1 ? 'comptes' : 'compte'}.`;
  rendrePagination(document.getElementById('pagination'), page.metadata, page.items.length, numero => {
    etatUtilisateurs.page = numero;
    chargerUtilisateurs();
  });
  if (page.items.length === 0) {
    ligneEtat(tbody, COLONNES_UTILISATEURS, 'vide', 'Aucun compte ne correspond à ces filtres.');
    return;
  }
  tbody.replaceChildren(...page.items.map(ligneUtilisateur));
  annoncer(`${resumePagination(page.metadata, page.items.length)} comptes affichés.`);
}

const TONS_STATUT = { active: 'succes', blocked: 'avertissement', suspended: 'danger' };

function ligneUtilisateur(utilisateur) {
  const nom = `${utilisateur.firstName} ${utilisateur.lastName}`;
  const admin = adminConnecte();
  const cEstMoi = admin && admin.id === utilisateur.id;

  const celluleNom = el('td', { className: 'nom' }, [
    nom,
    utilisateur.role === 'admin' ? el('span', { className: 'secondaire', texte: cEstMoi ? 'Administrateur (vous)' : 'Administrateur' }) : null
  ]);

  const statut = el('td', {}, [badgeStatut(libelle(LIBELLES_STATUT, utilisateur.status), TONS_STATUT[utilisateur.status] || 'neutre')]);
  if (utilisateur.status === 'blocked') {
    statut.append(el('span', {
      className: 'secondaire',
      texte: utilisateur.blockedUntil ? `jusqu'au ${formatDateHeure(utilisateur.blockedUntil)}` : 'sans date de fin'
    }));
  }

  const objectifs = Array.isArray(utilisateur.activityGoals) ? utilisateur.activityGoals.map(detailObjectifActivite) : [];
  // Détail des objectifs d'activité en infobulle, pour garder une ligne par compte comme la maquette
  const celluleObjectifs = el('td', { className: 'sans-retour', title: objectifs.length > 0 ? objectifs.join(' ; ') : null, texte: resumeObjectifs(utilisateur) });

  const connexion = el('td', {}, [
    utilisateur.lastLoginAt ? formatDate(utilisateur.lastLoginAt) : 'Jamais',
    el('span', { className: 'secondaire', texte: `${utilisateur.loginsLast30Days} sur 30 jours` })
  ]);

  return el('tr', {}, [
    celluleNom,
    el('td', { texte: utilisateur.email }),
    statut,
    el('td', { texte: formatDate(utilisateur.createdAt) }),
    el('td', { className: 'nombre', texte: formatNombre(utilisateur.activitiesCount) }),
    celluleObjectifs,
    connexion,
    el('td', { className: 'colonne-actions' }, menuActions(`Actions pour ${nom}`, actionsUtilisateur(utilisateur, nom)))
  ]);
}

// Actions proposées selon le statut ; l'API reste juge (son propre compte, un autre administrateur : 409)
function actionsUtilisateur(utilisateur, nom) {
  const actions = [];
  if (utilisateur.status !== 'active') actions.push({ texte: 'Réactiver', action: () => changerStatut(utilisateur, nom, 'active', '') });
  if (utilisateur.status === 'active') actions.push({ texte: 'Bloquer…', action: () => bloquer(utilisateur, nom) });
  if (utilisateur.status !== 'suspended') actions.push({ texte: 'Suspendre…', action: () => suspendre(utilisateur, nom) });
  actions.push({ texte: 'Supprimer le compte…', danger: true, action: () => supprimerUtilisateur(utilisateur, nom) });
  return actions;
}

async function bloquer(utilisateur, nom) {
  const choix = await demanderBlocage(nom);
  if (choix) changerStatut(utilisateur, nom, 'blocked', choix.finBlocage);
}

async function suspendre(utilisateur, nom) {
  const ok = await confirmer({
    titre: `Suspendre le compte de ${nom} ?`,
    texte: "La suspension n'a pas de date de fin. L'accès est coupé dès sa prochaine requête ; ses données sont conservées.",
    boutonConfirmer: 'Suspendre'
  });
  if (ok) changerStatut(utilisateur, nom, 'suspended', '');
}

// PATCH /backoffice/users/{userID}/status
async function changerStatut(utilisateur, nom, statut, finBlocage) {
  effacerMessages();
  try {
    const compte = await appelApi(`/backoffice/users/${segment(utilisateur.id)}/status`, {
      methode: 'PATCH',
      corps: corpsStatut(statut, finBlocage)
    });
    const messages = {
      active: `Le compte de ${nom} est réactivé.`,
      blocked: compte && compte.blockedUntil
        ? `Le compte de ${nom} est bloqué jusqu'au ${formatDateHeure(compte.blockedUntil)}.`
        : `Le compte de ${nom} est bloqué, sans date de fin.`,
      suspended: `Le compte de ${nom} est suspendu.`
    };
    montrerSucces(messages[statut]);
    chargerUtilisateurs();
  } catch (erreur) {
    await afficherAlerte(erreur.message);
  }
}

// DELETE /backoffice/users/{userID} après confirmation (RG43, maquette « Users delete confirmation »)
async function supprimerUtilisateur(utilisateur, nom) {
  const ok = await confirmer({
    titre: `Supprimer le compte de ${nom} ?`,
    texte: "Seront effacés : repas et leurs lignes, favoris, aliments personnalisés, activités, pesées, objectifs et consentements. Ce qui est dans l'app Santé de la personne n'est pas touché.",
    note: "L'action est définitive. Elle est inscrite au journal, sans le nom ni l'email du compte.",
    boutonConfirmer: 'Supprimer définitivement',
    danger: true
  });
  if (!ok) return;
  effacerMessages();
  try {
    await appelApi(`/backoffice/users/${segment(utilisateur.id)}`, { methode: 'DELETE' });
    montrerSucces(`Le compte de ${nom} et ses données sont supprimés.`);
    chargerUtilisateurs();
  } catch (erreur) {
    await afficherAlerte(erreur.message);
  }
}
