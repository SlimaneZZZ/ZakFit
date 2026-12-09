// Préparation du tableau de bord global (GET /backoffice/stats). Sans DOM : testé par tests/stats.test.js.

// Jour UTC AAAA-MM-JJ d'une date : l'API lit from et to en jours UTC
function jourUtc(date) {
  return date.toISOString().slice(0, 10);
}

// Les n derniers jours, aujourd'hui compris : { from, to }
function plageDerniersJours(n, maintenant = new Date()) {
  const debut = new Date(maintenant.getTime() - (n - 1) * 86400000);
  return { from: jourUtc(debut), to: jourUtc(maintenant) };
}

// Part en pour cent, arrondie à l'unité ; null si le total est nul
function pourcentage(partie, total) {
  if (!total) return null;
  return Math.round((partie / total) * 100);
}

// Numéro de semaine ISO d'un jour AAAA-MM-JJ
function semaineIso(jour) {
  const date = new Date(`${jour}T00:00:00Z`);
  const numeroJour = date.getUTCDay() || 7; // lundi = 1, dimanche = 7
  date.setUTCDate(date.getUTCDate() + 4 - numeroJour); // jeudi de la même semaine
  const debutAnnee = new Date(Date.UTC(date.getUTCFullYear(), 0, 1));
  return Math.ceil(((date - debutAnnee) / 86400000 + 1) / 7);
}

const MOIS_COURTS = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];

// Étiquette d'un point de la série : S48, 27/11 ou nov. 2026
function libellePeriode(debutPeriode, granularite) {
  const [annee, mois, jour] = debutPeriode.split('-');
  if (granularite === 'day') return `${jour}/${mois}`;
  if (granularite === 'month') return `${MOIS_COURTS[Number(mois) - 1]} ${annee}`;
  return `S${semaineIso(debutPeriode)}`;
}

const LIBELLES_GRANULARITE = { day: 'jour', week: 'semaine', month: 'mois' };

// Libellés des groupes des répartitions (RG47)
const LIBELLES_GROUPES = {
  '18-29': '18-29 ans',
  '30-44': '30-44 ans',
  '45+': '45 ans et plus',
  female: 'Femmes',
  male: 'Hommes',
  lose: 'Perte',
  maintain: 'Maintien',
  gain: 'Prise de masse'
};

// Répartition prête à afficher. Un groupe masqué par l'API (count null) reste masqué : jamais 0 (RG47).
// Renvoie { masquee, total, groupes: [{ cle, libelle, masque, valeur, part }] } ; part en % du total, null si masqué.
function presenterRepartition(repartition) {
  const masquee = !repartition || repartition.masked === true || repartition.total === null || repartition.total === undefined;
  const total = masquee ? null : repartition.total;
  const groupes = (repartition && Array.isArray(repartition.groups) ? repartition.groups : []).map(groupe => {
    const masque = masquee || groupe.masked === true || groupe.count === null || groupe.count === undefined;
    return {
      cle: groupe.key,
      libelle: LIBELLES_GROUPES[groupe.key] || String(groupe.key),
      masque,
      valeur: masque ? null : groupe.count,
      part: masque ? null : pourcentage(groupe.count, total)
    };
  });
  return { masquee, total, groupes };
}

// Nombre de consentants affiché dans le titre des répartitions : le plus grand total non masqué
function totalConsentants(distributions) {
  const totaux = ['ageBands', 'sex', 'goalOrientation']
    .map(cle => distributions && distributions[cle] ? distributions[cle] : null)
    .filter(r => r && r.masked !== true && typeof r.total === 'number')
    .map(r => r.total);
  return totaux.length ? Math.max(...totaux) : null;
}

// Plus grande valeur des séries (repas et séances), pour l'échelle des barres ; 0 si tout est vide
function maximumSeries(series) {
  return (series || []).reduce((max, point) => Math.max(max, point.meals || 0, point.activities || 0), 0);
}

if (typeof module !== 'undefined') {
  module.exports = {
    jourUtc, plageDerniersJours, pourcentage, semaineIso, libellePeriode, LIBELLES_GRANULARITE,
    LIBELLES_GROUPES, presenterRepartition, totalConsentants, maximumSeries
  };
}
