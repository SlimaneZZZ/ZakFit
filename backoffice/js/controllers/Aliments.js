// Aliments de base (UC34) : liste paginée, recherche, filtres ; désarchivage ; suppression ou archivage (RG46).

const COLONNES_ALIMENTS = 9;
const etatAliments = { page: 1, groupes: new Map() };
let numeroRequeteAliments = 0;

document.addEventListener('DOMContentLoaded', async () => {
  montrerSuccesRetenu();
  const formulaire = document.getElementById('filtres');
  formulaire.addEventListener('submit', evenement => {
    evenement.preventDefault();
    rechargerAliments();
  });
  formulaire.addEventListener('change', evenement => {
    if (evenement.target.name !== 'search') rechargerAliments();
  });
  document.getElementById('filtre-recherche').addEventListener('input', differer(rechargerAliments));
  await chargerGroupes();
  chargerAliments();
});

// GET /appios/food-groups : noms des groupes pour le filtre et la colonne « Groupe »
async function chargerGroupes() {
  try {
    const groupes = await appelApi('/appios/food-groups');
    const select = document.getElementById('filtre-groupe');
    groupes.forEach(groupe => {
      etatAliments.groupes.set(groupe.id, groupe.nameFr);
      select.append(el('option', { value: groupe.id, texte: groupe.nameFr }));
    });
  } catch (erreur) {
    montrerErreur(`Groupes d'aliments indisponibles : ${erreur.message}`);
  }
}

function valeurFiltre(nom) {
  return document.getElementById('filtres').elements.namedItem(nom).value;
}

function rechargerAliments() {
  etatAliments.page = 1;
  chargerAliments();
}

// GET /backoffice/foods
async function chargerAliments() {
  const tbody = document.getElementById('lignes');
  const pagination = document.getElementById('pagination');
  const filtres = {
    search: valeurFiltre('search').trim(),
    foodGroupID: valeurFiltre('foodGroupID'),
    archived: valeurFiltre('archived')
  };
  const erreurs = validerRecherche(filtres.search, 100);
  document.getElementById('aide-filtres').textContent = erreurs.map(erreur => erreur.message).join(' ');
  if (erreurs.length > 0) return;

  const numero = ++numeroRequeteAliments;
  ligneEtat(tbody, COLONNES_ALIMENTS, 'chargement', 'Chargement des aliments…');
  desactiverPagination(pagination);
  try {
    const page = await appelApi(cheminAliments(filtres, etatAliments.page));
    if (numero !== numeroRequeteAliments) return;
    if (page.items.length === 0 && page.metadata.total > 0 && etatAliments.page > 1) {
      etatAliments.page = dernierePage(page.metadata);
      chargerAliments();
      return;
    }
    afficherAliments(page);
  } catch (erreur) {
    if (numero !== numeroRequeteAliments) return;
    ligneEtat(tbody, COLONNES_ALIMENTS, 'erreur', erreur.message, chargerAliments);
    pagination.replaceChildren();
  }
}

function afficherAliments(page) {
  const tbody = document.getElementById('lignes');
  const total = page.metadata.total;
  document.getElementById('compte-total').textContent = `${total} ${total > 1 ? 'aliments' : 'aliment'}.`;
  rendrePagination(document.getElementById('pagination'), page.metadata, page.items.length, numero => {
    etatAliments.page = numero;
    chargerAliments();
  });
  if (page.items.length === 0) {
    ligneEtat(tbody, COLONNES_ALIMENTS, 'vide', 'Aucun aliment ne correspond à ces filtres.');
    return;
  }
  tbody.replaceChildren(...page.items.map(ligneAliment));
  annoncer(`${resumePagination(page.metadata, page.items.length)} aliments affichés.`);
}

function ligneAliment(aliment) {
  const statut = aliment.isArchived ? badgeStatut('Archivé', 'neutre') : badgeStatut('Actif', 'succes');
  return el('tr', {}, [
    celluleNomIllustree(illustrationAliment(aliment.ciqualCode), aliment.nameFr, aliment.nameEn),
    el('td', { texte: etatAliments.groupes.get(aliment.foodGroupID) || '—' }),
    el('td', { className: 'nombre', texte: formatNombre(aliment.kcal100g, 0) }),
    el('td', { className: 'nombre', texte: formatNombre(aliment.protein100g, 1) }),
    el('td', { className: 'nombre', texte: formatNombre(aliment.carbs100g, 1) }),
    el('td', { className: 'nombre', texte: formatNombre(aliment.fat100g, 1) }),
    el('td', { className: 'nombre', texte: formatNombre(aliment.usageCount) }),
    el('td', {}, statut),
    el('td', { className: 'colonne-actions' }, menuActions(`Actions pour ${aliment.nameFr}`, actionsAliment(aliment)))
  ]);
}

function actionsAliment(aliment) {
  const actions = [{ texte: 'Modifier et gérer les unités', action: () => { window.location.href = `FormulaireAliment.html?id=${encodeURIComponent(aliment.id)}`; } }];
  if (aliment.isArchived) actions.push({ texte: 'Désarchiver', action: () => desarchiverAliment(aliment) });
  else actions.push({ texte: 'Supprimer ou archiver…', danger: true, action: () => supprimerAliment(aliment) });
  return actions;
}

// PATCH /backoffice/foods/{foodID} { isArchived: false }
async function desarchiverAliment(aliment) {
  effacerMessages();
  try {
    await appelApi(`/backoffice/foods/${segment(aliment.id)}`, { methode: 'PATCH', corps: { isArchived: false } });
    montrerSucces(`« ${aliment.nameFr} » est désarchivé : il est de nouveau proposé.`);
    chargerAliments();
  } catch (erreur) {
    await afficherAlerte(erreur.message);
  }
}

// DELETE /backoffice/foods/{foodID} : l'API dit si l'aliment est supprimé ou archivé (RG46)
async function supprimerAliment(aliment) {
  const ok = await confirmer({
    titre: `Supprimer « ${aliment.nameFr} » ?`,
    texte: "Un aliment jamais utilisé est supprimé. Un aliment déjà utilisé dans un repas ou un favori est archivé : il n'est plus proposé, et les repas passés gardent leurs valeurs.",
    note: `Utilisations connues : ${aliment.usageCount}. L'action est inscrite au journal.`,
    boutonConfirmer: 'Supprimer ou archiver',
    danger: true
  });
  if (!ok) return;
  effacerMessages();
  try {
    const resultat = await appelApi(`/backoffice/foods/${segment(aliment.id)}`, { methode: 'DELETE' });
    montrerSucces(resultat && resultat.outcome === 'archived'
      ? `« ${aliment.nameFr} » est archivé : il est déjà utilisé, il n'est donc pas supprimé.`
      : `« ${aliment.nameFr} » est supprimé.`);
    chargerAliments();
  } catch (erreur) {
    await afficherAlerte(erreur.message);
  }
}
