// Dates, nombres et libellés en français. Sans DOM : testé par tests/format.test.js.

// Instant ISO de l'API → 27/11/2026, dans le fuseau du navigateur
function formatDate(iso) {
  if (!iso) return '—';
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return '—';
  return date.toLocaleDateString('fr-FR');
}

// Instant ISO de l'API → 27/11/2026 11:30
function formatDateHeure(iso) {
  if (!iso) return '—';
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return '—';
  const heure = date.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });
  return `${date.toLocaleDateString('fr-FR')} ${heure}`;
}

// Jour AAAA-MM-JJ → 27/11/2026, sans passer par un fuseau
function formatJour(jour) {
  const morceaux = /^(\d{4})-(\d{2})-(\d{2})$/.exec(jour || '');
  if (!morceaux) return '—';
  return `${morceaux[3]}/${morceaux[2]}/${morceaux[1]}`;
}

// Nombre à la française : 1 167 ; 8,5. Vide ou invalide : tiret.
function formatNombre(valeur, decimales = 0) {
  if (valeur === null || valeur === undefined || valeur === '') return '—';
  const nombre = Number(valeur);
  if (!Number.isFinite(nombre)) return '—';
  return nombre.toLocaleString('fr-FR', { minimumFractionDigits: decimales, maximumFractionDigits: decimales });
}

// Nombre sans zéros inutiles (25,4 ; 0 ; 0,023), jusqu'à 4 décimales
function formatValeur(valeur) {
  if (valeur === null || valeur === undefined || valeur === '') return '—';
  const nombre = Number(valeur);
  if (!Number.isFinite(nombre)) return '—';
  return nombre.toLocaleString('fr-FR', { maximumFractionDigits: 4 });
}

// Nombre de l'API vers un champ texte de formulaire : 8.5 → « 8,5 », null → « »
function versChamp(valeur) {
  if (valeur === null || valeur === undefined) return '';
  return String(valeur).replace('.', ',');
}

const LIBELLES_STATUT = { active: 'Actif', blocked: 'Bloqué', suspended: 'Suspendu' };
const LIBELLES_ROLE = { user: 'Utilisateur', admin: 'Administrateur' };
const LIBELLES_DIFFICULTE = { easy: 'Facile', moderate: 'Modérée', hard: 'Difficile' };
const LIBELLES_ACTION = {
  block: 'Blocage',
  suspend: 'Suspension',
  reactivate: 'Réactivation',
  delete_user: 'Suppression de compte',
  create: 'Création',
  update: 'Modification',
  archive: 'Archivage',
  delete: 'Suppression'
};
const LIBELLES_CIBLE = { user: 'Utilisateur', food: 'Aliment', activity_type: "Type d'activité" };
const LIBELLES_TYPE_REPAS = { breakfast: 'Petit-déjeuner', lunch: 'Déjeuner', dinner: 'Dîner', snack: 'Collation' };
const LIBELLES_MESURE = { sessions: 'séances', minutes: 'minutes', kcal: 'kcal' };
const LIBELLES_PERIODE_OBJECTIF = { day: 'par jour', week: 'par semaine', session: 'par séance' };

// Valeur d'une liste de l'API → libellé ; valeur inconnue : affichée telle quelle
function libelle(table, valeur) {
  if (valeur === null || valeur === undefined) return '—';
  return Object.prototype.hasOwnProperty.call(table, valeur) ? table[valeur] : String(valeur);
}

// Colonne « Objectifs définis » de la maquette : « Calculé · 2 d'activité », « Saisi · aucun » (RG45)
function resumeObjectifs(utilisateur) {
  const modes = { computed: 'Calculé', manual: 'Saisi' };
  const mode = modes[utilisateur.calorieGoalMode] || 'Non défini';
  const nombre = Array.isArray(utilisateur.activityGoals) ? utilisateur.activityGoals.length : 0;
  return `${mode} · ${nombre === 0 ? 'aucun' : `${nombre} d'activité`}`;
}

// Détail d'un objectif d'activité, sans donnée de santé : « 150 minutes par semaine (cardio) »
function detailObjectifActivite(objectif) {
  const categorie = objectif.activityCategoryCode ? ` (${objectif.activityCategoryCode})` : ' (toutes activités)';
  return `${objectif.targetValue} ${libelle(LIBELLES_MESURE, objectif.metric)} ${libelle(LIBELLES_PERIODE_OBJECTIF, objectif.period)}${categorie}`;
}

// Pied de tableau : « 1 à 10 sur 19 »
function resumePagination(metadata, nombreLignes) {
  if (!metadata || metadata.total === 0 || nombreLignes === 0) return 'Aucun résultat';
  const debut = (metadata.page - 1) * metadata.per + 1;
  const fin = debut + nombreLignes - 1;
  return `${debut} à ${fin} sur ${metadata.total}`;
}

// Dernière page d'une liste paginée (1 au moins)
function dernierePage(metadata) {
  if (!metadata || metadata.total === 0) return 1;
  return Math.max(1, Math.ceil(metadata.total / metadata.per));
}

if (typeof module !== 'undefined') {
  module.exports = {
    formatDate, formatDateHeure, formatJour, formatNombre, formatValeur, versChamp,
    LIBELLES_STATUT, LIBELLES_ROLE, LIBELLES_DIFFICULTE, LIBELLES_ACTION, LIBELLES_CIBLE, LIBELLES_TYPE_REPAS,
    libelle, resumeObjectifs, detailObjectifActivite, resumePagination, dernierePage
  };
}
