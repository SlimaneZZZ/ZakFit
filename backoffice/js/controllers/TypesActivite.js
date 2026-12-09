// Types d'activité (UC35) : liste paginée, recherche, filtres ; désarchivage ; suppression ou archivage (RG46).
// Le MET est affiché, jamais modifiable (RG29).

const COLONNES_TYPES = 8;
const etatTypes = { page: 1 };
let numeroRequeteTypes = 0;

document.addEventListener('DOMContentLoaded', async () => {
  montrerSuccesRetenu();
  const formulaire = document.getElementById('filtres');
  formulaire.addEventListener('submit', evenement => {
    evenement.preventDefault();
    rechargerTypes();
  });
  formulaire.addEventListener('change', evenement => {
    if (evenement.target.name !== 'search') rechargerTypes();
  });
  document.getElementById('filtre-recherche').addEventListener('input', differer(rechargerTypes));
  await chargerCategories();
  chargerTypes();
});

// GET /appios/activity-categories : catégories du filtre
async function chargerCategories() {
  try {
    const categories = await appelApi('/appios/activity-categories');
    const select = document.getElementById('filtre-categorie');
    categories.forEach(categorie => select.append(el('option', { value: categorie.id, texte: categorie.nameFr })));
  } catch (erreur) {
    montrerErreur(`Catégories indisponibles : ${erreur.message}`);
  }
}

function valeurFiltre(nom) {
  return document.getElementById('filtres').elements.namedItem(nom).value;
}

function rechargerTypes() {
  etatTypes.page = 1;
  chargerTypes();
}

// GET /backoffice/activity-types
async function chargerTypes() {
  const tbody = document.getElementById('lignes');
  const pagination = document.getElementById('pagination');
  const filtres = {
    search: valeurFiltre('search').trim(),
    activityCategoryID: valeurFiltre('activityCategoryID'),
    archived: valeurFiltre('archived')
  };
  const erreurs = validerRecherche(filtres.search, 80);
  document.getElementById('aide-filtres').textContent = erreurs.map(erreur => erreur.message).join(' ');
  if (erreurs.length > 0) return;

  const numero = ++numeroRequeteTypes;
  ligneEtat(tbody, COLONNES_TYPES, 'chargement', "Chargement des types d'activité…");
  desactiverPagination(pagination);
  try {
    const page = await appelApi(cheminTypesActivite(filtres, etatTypes.page));
    if (numero !== numeroRequeteTypes) return;
    if (page.items.length === 0 && page.metadata.total > 0 && etatTypes.page > 1) {
      etatTypes.page = dernierePage(page.metadata);
      chargerTypes();
      return;
    }
    afficherTypes(page);
  } catch (erreur) {
    if (numero !== numeroRequeteTypes) return;
    ligneEtat(tbody, COLONNES_TYPES, 'erreur', erreur.message, chargerTypes);
    pagination.replaceChildren();
  }
}

function afficherTypes(page) {
  const tbody = document.getElementById('lignes');
  const total = page.metadata.total;
  document.getElementById('compte-total').textContent = `${total} ${total > 1 ? 'types' : 'type'}.`;
  rendrePagination(document.getElementById('pagination'), page.metadata, page.items.length, numero => {
    etatTypes.page = numero;
    chargerTypes();
  });
  if (page.items.length === 0) {
    ligneEtat(tbody, COLONNES_TYPES, 'vide', "Aucun type d'activité ne correspond à ces filtres.");
    return;
  }
  tbody.replaceChildren(...page.items.map(ligneType));
  annoncer(`${resumePagination(page.metadata, page.items.length)} types affichés.`);
}

function ligneType(type) {
  const muscles = (type.muscleGroups || []).map(groupe => groupe.nameFr).join(', ');
  return el('tr', {}, [
    celluleNomIllustree(illustrationActivite(type.compendiumCode), type.nameFr, type.nameEn),
    el('td', { texte: type.activityCategory ? type.activityCategory.nameFr : '—' }),
    el('td', { texte: type.compendiumCode }),
    el('td', { className: 'nombre', texte: formatNombre(type.met, 1) }),
    el('td', { texte: libelle(LIBELLES_DIFFICULTE, type.difficulty) }),
    el('td', { texte: muscles || '—' }),
    el('td', {}, type.isArchived ? badgeStatut('Archivé', 'neutre') : badgeStatut('Actif', 'succes')),
    el('td', { className: 'colonne-actions' }, menuActions(`Actions pour ${type.nameFr}`, actionsType(type)))
  ]);
}

function actionsType(type) {
  const actions = [{ texte: 'Modifier', action: () => { window.location.href = `FormulaireTypeActivite.html?id=${encodeURIComponent(type.id)}`; } }];
  if (type.isArchived) actions.push({ texte: 'Désarchiver', action: () => desarchiverType(type) });
  else actions.push({ texte: 'Supprimer ou archiver…', danger: true, action: () => supprimerType(type) });
  return actions;
}

// PATCH /backoffice/activity-types/{activityTypeID} { isArchived: false }
async function desarchiverType(type) {
  effacerMessages();
  try {
    await appelApi(`/backoffice/activity-types/${segment(type.id)}`, { methode: 'PATCH', corps: { isArchived: false } });
    montrerSucces(`« ${type.nameFr} » est désarchivé : il est de nouveau proposé.`);
    chargerTypes();
  } catch (erreur) {
    await afficherAlerte(erreur.message);
  }
}

// DELETE /backoffice/activity-types/{activityTypeID} : supprimé s'il n'a jamais servi, archivé sinon (RG46)
async function supprimerType(type) {
  const ok = await confirmer({
    titre: `Supprimer « ${type.nameFr} » ?`,
    texte: "Un type jamais utilisé par une séance est supprimé. Un type déjà utilisé est archivé : il n'est plus proposé, mais l'historique reste lisible.",
    note: "L'action est inscrite au journal.",
    boutonConfirmer: 'Supprimer ou archiver',
    danger: true
  });
  if (!ok) return;
  effacerMessages();
  try {
    const resultat = await appelApi(`/backoffice/activity-types/${segment(type.id)}`, { methode: 'DELETE' });
    montrerSucces(resultat && resultat.outcome === 'archived'
      ? `« ${type.nameFr} » est archivé : il est déjà utilisé, il n'est donc pas supprimé.`
      : `« ${type.nameFr} » est supprimé.`);
    chargerTypes();
  } catch (erreur) {
    await afficherAlerte(erreur.message);
  }
}
