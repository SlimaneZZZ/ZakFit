// Tableau de bord global (UC36, US33) : GET /backoffice/stats avec la plage et le découpage choisis.
// Agrégats seulement. Une répartition masquée par l'API (moins de 5 personnes, RG47) est dite masquée, jamais 0.

let numeroRequeteStats = 0;
const nomsCategories = new Map();

document.addEventListener('DOMContentLoaded', async () => {
  document.querySelectorAll('.chiffre-icone[data-icone]').forEach(zone => zone.append(icone(zone.dataset.icone, 16)));

  const formulaire = document.getElementById('filtres');
  formulaire.addEventListener('change', evenement => {
    const nom = evenement.target.name;
    if (nom === 'plage') {
      const perso = evenement.target.value === 'perso';
      document.getElementById('plage-perso').hidden = !perso;
      if (perso) {
        preremplirPlagePerso();
        document.getElementById('plage-du').focus();
        return;
      }
    }
    // Les dates personnalisées s'appliquent avec le bouton
    if (nom === 'from' || nom === 'to') return;
    chargerStats();
  });
  formulaire.addEventListener('submit', evenement => {
    evenement.preventDefault();
    chargerStats();
  });

  await chargerNomsCategories();
  chargerStats();
});

function valeurFiltre(nom) {
  return document.getElementById('filtres').elements.namedItem(nom).value;
}

// Période personnalisée : part des 30 derniers jours
function preremplirPlagePerso() {
  const plage = plageDerniersJours(30);
  const du = document.getElementById('plage-du');
  const au = document.getElementById('plage-au');
  if (!du.value) du.value = plage.from;
  if (!au.value) au.value = plage.to;
}

function plageChoisie() {
  const choix = valeurFiltre('plage');
  if (choix === 'perso') return { from: valeurFiltre('from'), to: valeurFiltre('to') };
  return plageDerniersJours(Number(choix));
}

// GET /appios/activity-categories : noms des catégories des séances (sinon, le code est affiché)
async function chargerNomsCategories() {
  try {
    const categories = await appelApi('/appios/activity-categories');
    categories.forEach(categorie => nomsCategories.set(categorie.id, categorie.nameFr));
  } catch (erreur) {
    nomsCategories.clear();
  }
}

// GET /backoffice/stats?from&to&granularity
async function chargerStats() {
  const plage = plageChoisie();
  const granularite = valeurFiltre('granularity');
  const erreurs = validerPlage(plage.from, plage.to, { obligatoire: true, maxJours: 366 });
  document.getElementById('aide-filtres').textContent = erreurs.map(erreur => erreur.message).join(' ');
  if (erreurs.length > 0) return;

  const etat = document.getElementById('etat-stats');
  const tableau = document.getElementById('tableau');
  const numero = ++numeroRequeteStats;
  etat.className = 'etat-stats';
  etat.setAttribute('role', 'status');
  etat.replaceChildren('Chargement des statistiques…');
  etat.hidden = false;
  tableau.setAttribute('aria-busy', 'true');
  try {
    const stats = await appelApi(cheminStats(plage, granularite));
    if (numero !== numeroRequeteStats) return;
    afficherStats(stats);
    etat.hidden = true;
    tableau.hidden = false;
  } catch (erreur) {
    if (numero !== numeroRequeteStats) return;
    etat.className = 'etat-stats etat-stats-erreur';
    etat.setAttribute('role', 'alert');
    etat.replaceChildren(erreur.message, ' ',
      el('button', { type: 'button', className: 'btn btn-secondaire btn-petit', onclick: chargerStats, texte: 'Réessayer' }));
  } finally {
    tableau.removeAttribute('aria-busy');
  }
}

function texte(id, valeur) {
  document.getElementById(id).textContent = valeur;
}

function afficherStats(stats) {
  const vide = stats.users.total === 0 && stats.meals.total === 0 && stats.activities.total === 0 && stats.logins.total === 0;
  texte('periode', `Du ${formatJour(stats.from)} au ${formatJour(stats.to)} (jours UTC), séries par ${LIBELLES_GRANULARITE[stats.granularity] || stats.granularity}.${vide ? ' Aucune donnée sur cette période.' : ''}`);

  // Chiffres clés
  texte('kpi-inscrits', formatNombre(stats.users.total));
  texte('kpi-inscrits-detail', `+${formatNombre(stats.users.registeredInPeriod)} sur la période`);
  const statuts = stats.users.byStatus;
  texte('kpi-statuts', `${formatNombre(statuts.active)} actifs · ${formatNombre(statuts.blocked)} bloqués · ${formatNombre(statuts.suspended)} suspendus`);
  texte('kpi-actifs', formatNombre(stats.users.activeInPeriod));
  texte('kpi-connexions', `${formatNombre(stats.logins.total)} connexions, ${formatNombre(stats.logins.averagePerActiveUser, 1)} par actif`);
  texte('kpi-repas', formatNombre(stats.meals.total));
  texte('kpi-repas-detail', stats.meals.byType.map(type => `${libelle(LIBELLES_TYPE_REPAS, type.key)} ${formatNombre(type.count)}`).join(' · ') || 'aucun repas');
  texte('kpi-seances', formatNombre(stats.activities.total));
  texte('kpi-seances-detail', `${formatNombre(stats.activities.totalMinutes)} minutes au total`);

  afficherGraphique(stats);
  afficherObjectifs(stats);
  afficherBarres(document.getElementById('repas-par-type'),
    stats.meals.byType.map(type => ({ libelle: libelle(LIBELLES_TYPE_REPAS, type.key), valeur: type.count, detail: formatNombre(type.count) })),
    'Aucun repas sur la période.');
  afficherBarres(document.getElementById('seances-par-categorie'),
    stats.activities.byCategory.map(categorie => ({
      libelle: nomsCategories.get(categorie.activityCategoryID) || categorie.code,
      valeur: categorie.count,
      detail: `${formatNombre(categorie.count)} · ${formatNombre(categorie.minutes)} min`
    })),
    'Aucune séance sur la période.');
  afficherRepartitions(stats.distributions);
}

// Barres groupées repas (orange) et séances (bleu) ; le détail chiffré est dans le tableau qui suit (accessible)
function afficherGraphique(stats) {
  const nomPeriode = LIBELLES_GRANULARITE[stats.granularity] || stats.granularity;
  texte('titre-graphique', `Repas et séances par ${nomPeriode}`);
  const graphique = document.getElementById('graphique');
  const maximum = maximumSeries(stats.series);
  if (stats.series.length === 0 || maximum === 0) {
    graphique.replaceChildren(el('p', { className: 'graphique-vide', texte: 'Aucun repas ni séance sur la période.' }));
  } else {
    graphique.replaceChildren(...stats.series.map(point => {
      const barreRepas = el('span', { className: 'barre barre-repas', title: `Repas : ${point.meals}` });
      const barreSeances = el('span', { className: 'barre barre-seances', title: `Séances : ${point.activities}` });
      barreRepas.style.height = `${(point.meals / maximum) * 100}%`;
      barreSeances.style.height = `${(point.activities / maximum) * 100}%`;
      return el('div', { className: 'groupe-barres' }, [
        el('div', { className: 'barres' }, [barreRepas, barreSeances]),
        el('span', { className: 'etiquette', texte: libellePeriode(point.periodStart, stats.granularity) })
      ]);
    }));
  }
  const tbody = document.getElementById('lignes-series');
  if (stats.series.length === 0) {
    ligneEtat(tbody, 6, 'vide', 'Aucune période.');
    return;
  }
  tbody.replaceChildren(...stats.series.map(point => el('tr', {}, [
    el('td', { texte: `${libellePeriode(point.periodStart, stats.granularity)} (à partir du ${formatJour(point.periodStart)})` }),
    el('td', { className: 'nombre', texte: formatNombre(point.registrations) }),
    el('td', { className: 'nombre', texte: formatNombre(point.logins) }),
    el('td', { className: 'nombre', texte: formatNombre(point.activeUsers) }),
    el('td', { className: 'nombre', texte: formatNombre(point.meals) }),
    el('td', { className: 'nombre', texte: formatNombre(point.activities) })
  ])));
}

// Ligne « libellé, partie / total, barre de progression »
function ligneRatio(libelleRatio, partie, total, aide) {
  const part = pourcentage(partie, total);
  const barre = el('span', { className: 'progression-remplie' });
  barre.style.width = `${part === null ? 0 : part}%`;
  return el('div', { className: 'objectif' }, [
    el('div', { className: 'objectif-entete' }, [
      el('span', { texte: libelleRatio }),
      el('strong', { texte: total ? `${formatNombre(partie)} / ${formatNombre(total)}` : '—' })
    ]),
    el('span', { className: 'progression', role: 'img', 'aria-label': part === null ? 'aucune donnée' : `${part} %` }, barre),
    el('p', { className: 'chiffre-detail', texte: total ? `${part} % · ${aide}` : `Aucune donnée · ${aide}` })
  ]);
}

function afficherObjectifs(stats) {
  const objectifs = stats.goals;
  document.getElementById('objectifs').replaceChildren(
    ligneRatio("Utilisateurs avec un objectif d'activité", objectifs.usersWithActivityGoals, stats.users.total, 'objectifs en cours, toutes mesures confondues'),
    ligneRatio("Périodes d'objectif d'activité atteintes", objectifs.activityGoalPeriodsReached, objectifs.activityGoalPeriodsEvaluated, 'jours ou semaines clos de la période'),
    ligneRatio("Jours dans l'objectif calorique", objectifs.loggedDaysWithinCalorieTarget, objectifs.loggedDays, 'entre 90 et 110 % de la cible du jour'),
    el('div', { className: 'objectif-entete' }, [
      el('span', { texte: 'Objectif calorique : calculé / saisi' }),
      el('strong', { texte: `${formatNombre(objectifs.calorieGoalModes.computed)} / ${formatNombre(objectifs.calorieGoalModes.manual)}` })
    ])
  );
}

// Liste de barres horizontales (repas par type, séances par catégorie)
function afficherBarres(conteneur, lignes, messageVide) {
  const maximum = lignes.reduce((max, ligne) => Math.max(max, ligne.valeur), 0);
  if (maximum === 0) {
    conteneur.replaceChildren(el('p', { className: 'chiffre-detail', texte: messageVide }));
    return;
  }
  conteneur.replaceChildren(...lignes.map(ligne => {
    const barre = el('span', { className: 'progression-remplie' });
    barre.style.width = `${(ligne.valeur / maximum) * 100}%`;
    return el('div', { className: 'ligne-barre' }, [
      el('span', { className: 'ligne-barre-libelle', texte: ligne.libelle }),
      el('span', { className: 'progression', 'aria-hidden': 'true' }, barre),
      el('span', { className: 'ligne-barre-valeur', texte: ligne.detail })
    ]);
  }));
}

// Répartitions par âge, sexe et orientation (RG47) : un groupe masqué s'affiche « masqué », jamais 0
function afficherRepartitions(distributions) {
  const total = totalConsentants(distributions);
  texte('titre-repartitions', total === null
    ? 'Répartitions des utilisateurs consentants'
    : `Répartitions des ${formatNombre(total)} utilisateurs consentants`);
  const colonnes = [['ageBands', 'Âge'], ['sex', 'Sexe'], ['goalOrientation', 'Orientation']];
  document.getElementById('repartitions').replaceChildren(...colonnes.map(([cle, titre]) => {
    const repartition = presenterRepartition(distributions ? distributions[cle] : null);
    const colonne = el('div', { className: 'repartition' }, el('h3', { className: 'repartition-titre', texte: titre }));
    if (repartition.masquee) {
      colonne.append(el('p', { className: 'repartition-masquee', texte: 'Répartition masquée : moins de 5 personnes au total.' }));
      return colonne;
    }
    repartition.groupes.forEach(groupe => {
      const barre = el('span', { className: groupe.masque ? 'progression-remplie progression-masquee' : 'progression-remplie' });
      barre.style.width = groupe.masque ? '100%' : `${groupe.part}%`;
      colonne.append(el('div', { className: 'ligne-barre' }, [
        el('span', { className: 'ligne-barre-libelle', texte: groupe.libelle }),
        el('span', { className: 'progression', 'aria-hidden': 'true' }, barre),
        el('span', { className: groupe.masque ? 'ligne-barre-valeur valeur-masquee' : 'ligne-barre-valeur' },
          groupe.masque ? ['Masqué', el('span', { className: 'sr-only', texte: ' (moins de 5 personnes)' })] : formatNombre(groupe.valeur))
      ]));
    });
    return colonne;
  }));
}
