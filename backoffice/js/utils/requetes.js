// Construction des requêtes vers l'API : adresses avec paramètres, corps JSON.
// Sans DOM : testé par tests/requetes.test.js. Les noms suivent docs/conception/api/openapi.yaml.

// Chemin + paramètres non vides : construireChemin('/backoffice/users', { page: 2, search: '' }) → '/backoffice/users?page=2'
function construireChemin(chemin, parametres = {}) {
  const recherche = new URLSearchParams();
  Object.entries(parametres).forEach(([cle, valeur]) => {
    if (valeur === undefined || valeur === null) return;
    const texte = String(valeur).trim();
    if (texte !== '') recherche.append(cle, texte);
  });
  const suite = recherche.toString();
  return suite ? `${chemin}?${suite}` : chemin;
}

// Identifiant mis dans un chemin : encodé, pour qu'il ne puisse pas changer la route
function segment(identifiant) {
  return encodeURIComponent(String(identifiant));
}

// GET /backoffice/users : filtres, tri de la liste blanche, pagination
const TRIS_UTILISATEURS = ['createdAt', 'lastName', 'email', 'status', 'activitiesCount', 'lastLoginAt'];

function cheminUtilisateurs(filtres, page, per = 10) {
  const tri = TRIS_UTILISATEURS.includes(filtres.sort) ? filtres.sort : 'createdAt';
  return construireChemin('/backoffice/users', {
    search: filtres.search,
    status: filtres.status,
    role: filtres.role,
    registeredFrom: filtres.registeredFrom,
    registeredTo: filtres.registeredTo,
    minActivities: filtres.minActivities,
    maxActivities: filtres.maxActivities,
    goalReached: filtres.goalReached,
    sort: tri,
    order: filtres.order === 'asc' ? 'asc' : 'desc',
    page,
    per
  });
}

// GET /backoffice/foods
function cheminAliments(filtres, page, per = 10) {
  return construireChemin('/backoffice/foods', {
    search: filtres.search,
    foodGroupID: filtres.foodGroupID,
    archived: filtres.archived,
    lang: 'fr',
    page,
    per
  });
}

// GET /backoffice/activity-types
function cheminTypesActivite(filtres, page, per = 10) {
  return construireChemin('/backoffice/activity-types', {
    search: filtres.search,
    activityCategoryID: filtres.activityCategoryID,
    archived: filtres.archived,
    lang: 'fr',
    page,
    per
  });
}

// GET /backoffice/admin-actions
function cheminJournal(filtres, page, per = 10) {
  return construireChemin('/backoffice/admin-actions', {
    action: filtres.action,
    targetKind: filtres.targetKind,
    from: filtres.from,
    to: filtres.to,
    page,
    per
  });
}

// GET /backoffice/stats : plage obligatoire, granularité facultative
function cheminStats(plage, granularite) {
  return construireChemin('/backoffice/stats', { from: plage.from, to: plage.to, granularity: granularite });
}

// Instant ISO sans millisecondes, comme l'attend le décodeur de l'API : 2026-12-15T09:30:00Z
function instantIso(date) {
  return date.toISOString().replace(/\.\d{3}Z$/, 'Z');
}

// PATCH /backoffice/users/{id}/status. Fin de blocage facultative, seulement pour « blocked » (RG06).
// finBlocage : valeur d'un <input type="datetime-local"> (heure du navigateur), ou vide.
function corpsStatut(statut, finBlocage) {
  const corps = { status: statut };
  if (statut === 'blocked' && finBlocage) {
    corps.blockedUntil = instantIso(new Date(finBlocage));
  }
  return corps;
}

// Corps d'un aliment de base (POST et PATCH /backoffice/foods). valeurs : champs déjà lus et convertis.
// Le PATCH envoie l'état complet du formulaire : l'API contrôle l'état final (RG18, RG21).
function corpsAliment(valeurs) {
  return {
    nameFr: valeurs.nameFr.trim(),
    nameEn: valeurs.nameEn.trim(),
    foodGroupID: valeurs.foodGroupID,
    kcal100g: valeurs.kcal100g,
    protein100g: valeurs.protein100g,
    carbs100g: valeurs.carbs100g,
    fat100g: valeurs.fat100g,
    fiber100g: valeurs.fiber100g,
    alcohol100g: valeurs.alcohol100g,
    containsMeat: Boolean(valeurs.containsMeat),
    containsPork: Boolean(valeurs.containsPork),
    containsAnimalProduct: Boolean(valeurs.containsAnimalProduct),
    containsAlcohol: Boolean(valeurs.containsAlcohol),
    labelsVerified: Boolean(valeurs.labelsVerified),
    allergenIDs: Array.from(new Set(valeurs.allergenIDs || []))
  };
}

// POST /backoffice/foods/{id}/portions : les deux libellés sont obligatoires pour un aliment de base
function corpsUnite(valeurs) {
  const provenance = (valeurs.provenance || '').trim();
  return {
    labelFr: valeurs.labelFr.trim(),
    labelEn: valeurs.labelEn.trim(),
    grams: valeurs.grams,
    provenance: provenance === '' ? null : provenance
  };
}

// Texte facultatif : vide → null
function texteOuNull(texte) {
  const propre = (texte || '').trim();
  return propre === '' ? null : propre;
}

// POST /backoffice/activity-types. difficulty vide : tirée du MET par l'API (RG29).
function corpsCreationType(valeurs) {
  return {
    compendiumCode: valeurs.compendiumCode.trim(),
    nameFr: valeurs.nameFr.trim(),
    nameEn: valeurs.nameEn.trim(),
    met: valeurs.met,
    difficulty: valeurs.difficulty ? valeurs.difficulty : null,
    instructionsFr: texteOuNull(valeurs.instructionsFr),
    instructionsEn: texteOuNull(valeurs.instructionsEn),
    activityCategoryID: valeurs.activityCategoryID,
    muscleGroupIDs: Array.from(new Set(valeurs.muscleGroupIDs || []))
  };
}

// PATCH /backoffice/activity-types/{id}. Jamais de MET ni de code du Compendium : l'API répond 400 (RG29).
function corpsModificationType(valeurs) {
  const corps = {
    nameFr: valeurs.nameFr.trim(),
    nameEn: valeurs.nameEn.trim(),
    instructionsFr: texteOuNull(valeurs.instructionsFr),
    instructionsEn: texteOuNull(valeurs.instructionsEn),
    activityCategoryID: valeurs.activityCategoryID,
    muscleGroupIDs: Array.from(new Set(valeurs.muscleGroupIDs || []))
  };
  if (valeurs.difficulty) corps.difficulty = valeurs.difficulty;
  return corps;
}

if (typeof module !== 'undefined') {
  module.exports = {
    construireChemin, segment, TRIS_UTILISATEURS, cheminUtilisateurs, cheminAliments, cheminTypesActivite,
    cheminJournal, cheminStats, instantIso, corpsStatut, corpsAliment, corpsUnite, texteOuNull,
    corpsCreationType, corpsModificationType
  };
}
