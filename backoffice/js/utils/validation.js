// Contrôles des formulaires, alignés sur ceux de l'API (RG06, RG18 à RG21, RG29). L'API reste juge.
// Sans DOM : testé par tests/validation.test.js. Chaque fonction renvoie une liste d'erreurs { champ, message }.

// Longueur comptée en points de code, comme MariaDB et l'API
function longueur(texte) {
  return Array.from(texte || '').length;
}

// Lit un nombre saisi, avec une virgule ou un point. Vide → null ; invalide → NaN.
function lireNombre(texte) {
  const propre = String(texte ?? '').trim().replace(/\s/g, '').replace(',', '.');
  if (propre === '') return null;
  if (!/^-?\d+(\.\d+)?$/.test(propre)) return NaN;
  return Number(propre);
}

// Lit un entier positif saisi (filtres du nombre d'activités). Vide → null ; invalide → NaN.
function lireEntier(texte) {
  const propre = String(texte ?? '').trim();
  if (propre === '') return null;
  if (!/^\d+$/.test(propre)) return NaN;
  return Number(propre);
}

// Recherche : vide, ou de 2 à max caractères après les espaces retirés
function validerRecherche(texte, max) {
  const propre = (texte || '').trim();
  if (propre === '') return [];
  if (longueur(propre) < 2) return [{ champ: 'search', message: 'Saisissez au moins 2 caractères pour rechercher.' }];
  if (longueur(propre) > max) return [{ champ: 'search', message: `La recherche fait ${max} caractères au plus.` }];
  return [];
}

// Énergie calculée avec les coefficients du règlement UE 1169/2011 (RG18)
function energieCalculee(v) {
  return 4 * v.protein100g + 4 * v.carbs100g + 9 * v.fat100g + 2 * (v.fiber100g || 0) + 7 * (v.alcohol100g || 0);
}

// Écart toléré : 20 kcal ou 20 % de l'énergie déclarée, au plus favorable (RG18)
function energieCoherente(declaree, calculee) {
  return Math.abs(declaree - calculee) <= Math.max(20, declaree * 0.2) + 1e-9;
}

function dansBornes(valeur, min, max) {
  return typeof valeur === 'number' && Number.isFinite(valeur) && valeur >= min && valeur <= max;
}

// Aliment de base (RG18, RG19, RG21) : valeurs pour 100 g déjà lues par lireNombre
function validerAliment(v) {
  const erreurs = [];
  const nameFr = (v.nameFr || '').trim();
  const nameEn = (v.nameEn || '').trim();
  if (longueur(nameFr) < 1 || longueur(nameFr) > 150) erreurs.push({ champ: 'nameFr', message: 'Le nom français fait de 1 à 150 caractères.' });
  if (longueur(nameEn) < 1 || longueur(nameEn) > 150) erreurs.push({ champ: 'nameEn', message: "Le nom anglais est obligatoire pour un aliment de base (150 caractères au plus)." });
  if (!v.foodGroupID) erreurs.push({ champ: 'foodGroupID', message: "Choisissez le groupe de l'aliment." });

  if (!dansBornes(v.kcal100g, 0, 900)) erreurs.push({ champ: 'kcal100g', message: "L'énergie va de 0 à 900 kcal pour 100 g." });
  const macros = [['protein100g', 'Les protéines'], ['carbs100g', 'Les glucides'], ['fat100g', 'Les lipides']];
  macros.forEach(([champ, nom]) => {
    if (!dansBornes(v[champ], 0, 100)) erreurs.push({ champ, message: `${nom} vont de 0 à 100 g pour 100 g.` });
  });
  [['fiber100g', 'Les fibres'], ['alcohol100g', "L'alcool"]].forEach(([champ, nom]) => {
    if (v[champ] !== null && !dansBornes(v[champ], 0, 100)) {
      erreurs.push({ champ, message: `${nom} : de 0 à 100 g pour 100 g, ou laisser vide si inconnu.` });
    }
  });
  if (erreurs.length > 0) return erreurs;

  // Somme des macros : jusqu'à 100,5 g pour un aliment de base (arrondis de CIQUAL)
  if (v.protein100g + v.carbs100g + v.fat100g > 100.5 + 1e-9) {
    erreurs.push({ champ: 'fat100g', message: 'Protéines, glucides et lipides font 100,5 g au plus pour 100 g.' });
  }
  const calculee = energieCalculee(v);
  if (!energieCoherente(v.kcal100g, calculee)) {
    const arrondi = Math.round(calculee);
    erreurs.push({ champ: 'kcal100g', message: `L'énergie déclarée s'éloigne trop de l'énergie calculée (${arrondi} kcal) : écart toléré de 20 kcal ou 20 %.` });
  }
  // Étiquettes cohérentes (RG21)
  if (v.containsPork && !v.containsMeat) erreurs.push({ champ: 'containsMeat', message: 'Le porc implique la viande.' });
  if (v.containsMeat && !v.containsAnimalProduct) erreurs.push({ champ: 'containsAnimalProduct', message: 'La viande implique un produit animal.' });
  if (v.alcohol100g !== null && v.alcohol100g >= 0.5 && !v.containsAlcohol) {
    erreurs.push({ champ: 'containsAlcohol', message: "0,5 g d'alcool pour 100 g ou plus implique l'étiquette alcool." });
  }
  return erreurs;
}

// Unité d'un aliment de base (RG20, RG49)
function validerUnite(v) {
  const erreurs = [];
  const labelFr = (v.labelFr || '').trim();
  const labelEn = (v.labelEn || '').trim();
  if (longueur(labelFr) < 1 || longueur(labelFr) > 120) erreurs.push({ champ: 'labelFr', message: 'Le libellé français fait de 1 à 120 caractères.' });
  if (longueur(labelEn) < 1 || longueur(labelEn) > 120) erreurs.push({ champ: 'labelEn', message: 'Le libellé anglais est obligatoire (120 caractères au plus).' });
  if (!(typeof v.grams === 'number' && Number.isFinite(v.grams) && v.grams > 0 && v.grams <= 2000)) {
    erreurs.push({ champ: 'grams', message: 'Le poids va de plus de 0 à 2 000 g.' });
  }
  if (longueur((v.provenance || '').trim()) > 200) erreurs.push({ champ: 'provenance', message: 'La provenance fait 200 caractères au plus.' });
  return erreurs;
}

// MET du Compendium : de 1 à 999,9, une décimale au plus (RG29)
function metValide(texte) {
  const propre = String(texte ?? '').trim();
  if (!/^\d{1,3}([.,]\d)?$/.test(propre)) return false;
  return dansBornes(lireNombre(propre), 1, 999.9);
}

// Type d'activité (RG29). creation : le code et le MET ne sont contrôlés qu'à la création.
function validerTypeActivite(v, creation) {
  const erreurs = [];
  if (creation) {
    if (!/^\d{5}$/.test((v.compendiumCode || '').trim())) erreurs.push({ champ: 'compendiumCode', message: 'Le code du Compendium compte 5 chiffres.' });
    if (!metValide(v.metTexte)) erreurs.push({ champ: 'met', message: 'Le MET va de 1 à 999,9, avec une décimale au plus.' });
  }
  [['nameFr', 'Le nom français'], ['nameEn', 'Le nom anglais']].forEach(([champ, nom]) => {
    const texte = (v[champ] || '').trim();
    if (longueur(texte) < 1 || longueur(texte) > 80) erreurs.push({ champ, message: `${nom} fait de 1 à 80 caractères.` });
  });
  if (!v.activityCategoryID) erreurs.push({ champ: 'activityCategoryID', message: 'Choisissez une catégorie.' });
  [['instructionsFr', 'Les instructions en français'], ['instructionsEn', 'Les instructions en anglais']].forEach(([champ, nom]) => {
    if (longueur((v[champ] || '').trim()) > 2000) erreurs.push({ champ, message: `${nom} font 2 000 caractères au plus.` });
  });
  return erreurs;
}

// Fin de blocage facultative ; si elle est donnée, elle doit être dans le futur (RG06)
function validerFinBlocage(valeur, maintenant = new Date()) {
  if (!valeur) return [];
  const date = new Date(valeur);
  if (Number.isNaN(date.getTime())) return [{ champ: 'blockedUntil', message: 'La date de fin est invalide.' }];
  if (date.getTime() <= maintenant.getTime()) return [{ champ: 'blockedUntil', message: 'La date de fin doit être dans le futur.' }];
  return [];
}

// Nombre de jours entre deux jours AAAA-MM-JJ (fin incluse non comptée)
function ecartJours(debut, fin) {
  return Math.round((Date.parse(`${fin}T00:00:00Z`) - Date.parse(`${debut}T00:00:00Z`)) / 86400000);
}

// Plage de dates : obligatoire ou non, fin jamais avant le début, maxJours au plus (366 pour les statistiques)
function validerPlage(debut, fin, { obligatoire = false, maxJours = null } = {}) {
  const jour = /^\d{4}-\d{2}-\d{2}$/;
  if (!debut || !fin) {
    return obligatoire ? [{ champ: 'plage', message: 'Indiquez le début et la fin de la période.' }] : [];
  }
  if (!jour.test(debut) || !jour.test(fin)) return [{ champ: 'plage', message: 'Les dates sont invalides.' }];
  if (fin < debut) return [{ champ: 'plage', message: 'La fin de la période ne peut pas précéder son début.' }];
  if (maxJours !== null && ecartJours(debut, fin) >= maxJours) {
    return [{ champ: 'plage', message: `La période couvre ${maxJours} jours au plus.` }];
  }
  return [];
}

// Bornes du nombre d'activités : entiers positifs, minimum pas au-dessus du maximum
function validerBornesActivites(min, max) {
  const erreurs = [];
  if (Number.isNaN(min)) erreurs.push({ champ: 'minActivities', message: "Le minimum d'activités est un entier positif." });
  if (Number.isNaN(max)) erreurs.push({ champ: 'maxActivities', message: "Le maximum d'activités est un entier positif." });
  if (erreurs.length === 0 && min !== null && max !== null && min > max) {
    erreurs.push({ champ: 'minActivities', message: 'Le minimum ne peut pas dépasser le maximum.' });
  }
  return erreurs;
}

if (typeof module !== 'undefined') {
  module.exports = {
    longueur, lireNombre, lireEntier, validerRecherche, energieCalculee, energieCoherente, validerAliment,
    validerUnite, metValide, validerTypeActivite, validerFinBlocage, ecartJours, validerPlage, validerBornesActivites
  };
}
