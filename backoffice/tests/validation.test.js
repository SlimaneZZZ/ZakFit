// Contrôles des formulaires, alignés sur l'API : node --test backoffice/tests/*.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const v = require('../js/utils/validation.js');

const champs = erreurs => erreurs.map(erreur => erreur.champ);

// Pain de mie complet (valeurs de la maquette)
const pain = {
  nameFr: 'Pain de mie complet', nameEn: 'Wholemeal sandwich bread', foodGroupID: 'g',
  kcal100g: 257, protein100g: 8, carbs100g: 41.8, fat100g: 4.1, fiber100g: 6, alcohol100g: null,
  containsMeat: false, containsPork: false, containsAnimalProduct: false, containsAlcohol: false
};

test('lecture des nombres : virgule ou point, vide → null, invalide → NaN', () => {
  assert.equal(v.lireNombre('8,5'), 8.5);
  assert.equal(v.lireNombre(' 41.8 '), 41.8);
  assert.equal(v.lireNombre(''), null);
  assert.ok(Number.isNaN(v.lireNombre('12abc')));
  assert.ok(Number.isNaN(v.lireNombre('1e3')));
  assert.equal(v.lireEntier('3'), 3);
  assert.ok(Number.isNaN(v.lireEntier('-1')));
});

test('recherche : vide ou de 2 à max caractères', () => {
  assert.deepEqual(v.validerRecherche('', 100), []);
  assert.deepEqual(v.validerRecherche('   ', 100), []);
  assert.equal(v.validerRecherche('z', 100).length, 1);
  assert.deepEqual(v.validerRecherche('za', 100), []);
  assert.equal(v.validerRecherche('x'.repeat(81), 80).length, 1);
});

test('aliment valide', () => {
  assert.deepEqual(v.validerAliment(pain), []);
});

test('aliment de base : nom anglais et groupe obligatoires (RG19)', () => {
  assert.deepEqual(champs(v.validerAliment({ ...pain, nameEn: ' ', foodGroupID: '' })), ['nameEn', 'foodGroupID']);
});

test('bornes RG18 : énergie 0 à 900, macros 0 à 100, champs facultatifs vides permis', () => {
  assert.deepEqual(champs(v.validerAliment({ ...pain, kcal100g: 901 })), ['kcal100g']);
  assert.deepEqual(champs(v.validerAliment({ ...pain, protein100g: -1 })), ['protein100g']);
  assert.deepEqual(champs(v.validerAliment({ ...pain, carbs100g: null })), ['carbs100g']);
  assert.deepEqual(champs(v.validerAliment({ ...pain, fat100g: NaN })), ['fat100g']);
  assert.deepEqual(champs(v.validerAliment({ ...pain, fiber100g: 101 })), ['fiber100g']);
  assert.deepEqual(v.validerAliment({ ...pain, fiber100g: null }), []);
});

test('somme des macros : 100,5 g au plus pour un aliment de base', () => {
  const huile = { ...pain, kcal100g: 900, protein100g: 0, carbs100g: 0.5, fat100g: 100, fiber100g: null };
  assert.deepEqual(v.validerAliment(huile), []);
  assert.ok(champs(v.validerAliment({ ...huile, carbs100g: 0.6 })).includes('fat100g'));
});

test('énergie cohérente : 20 kcal ou 20 % au plus favorable (RG18)', () => {
  assert.equal(v.energieCalculee({ protein100g: 10, carbs100g: 10, fat100g: 10, fiber100g: 1, alcohol100g: 1 }), 179);
  assert.equal(v.energieCoherente(100, 120), true); // 20 kcal
  assert.equal(v.energieCoherente(100, 121), false);
  assert.equal(v.energieCoherente(500, 600), true); // 20 % de 500
  assert.equal(v.energieCoherente(500, 601), false);
  assert.ok(champs(v.validerAliment({ ...pain, kcal100g: 400 })).includes('kcal100g'));
});

test('étiquettes cohérentes (RG21)', () => {
  const jambon = { ...pain, kcal100g: 120, protein100g: 20, carbs100g: 1, fat100g: 4, fiber100g: null };
  assert.deepEqual(champs(v.validerAliment({ ...jambon, containsPork: true })), ['containsMeat']);
  assert.deepEqual(champs(v.validerAliment({ ...jambon, containsPork: true, containsMeat: true })), ['containsAnimalProduct']);
  assert.deepEqual(v.validerAliment({ ...jambon, containsPork: true, containsMeat: true, containsAnimalProduct: true }), []);
  const biere = { ...pain, kcal100g: 40, protein100g: 0.4, carbs100g: 3.4, fat100g: 0, fiber100g: null, alcohol100g: 3.6 };
  assert.deepEqual(champs(v.validerAliment(biere)), ['containsAlcohol']);
  assert.deepEqual(v.validerAliment({ ...biere, containsAlcohol: true }), []);
});

test('unité : libellés obligatoires, poids de plus de 0 à 2 000 g (RG20)', () => {
  assert.deepEqual(v.validerUnite({ labelFr: '1 tranche', labelEn: '1 slice', grams: 30, provenance: '' }), []);
  assert.deepEqual(champs(v.validerUnite({ labelFr: '', labelEn: '', grams: 0, provenance: 'x'.repeat(201) })), ['labelFr', 'labelEn', 'grams', 'provenance']);
  assert.deepEqual(champs(v.validerUnite({ labelFr: 'a', labelEn: 'a', grams: 2000.01 })), ['grams']);
});

test('MET : 1 à 999,9, une décimale au plus (RG29)', () => {
  assert.equal(v.metValide('4,8'), true);
  assert.equal(v.metValide('999.9'), true);
  assert.equal(v.metValide('1'), true);
  assert.equal(v.metValide('0.9'), false);
  assert.equal(v.metValide('4.85'), false);
  assert.equal(v.metValide('1000'), false);
});

test('type d’activité : code et MET contrôlés seulement à la création', () => {
  const type = { compendiumCode: '1720', metTexte: '4,85', nameFr: 'Marche rapide', nameEn: 'Brisk walk', activityCategoryID: 'c', instructionsFr: '', instructionsEn: '' };
  assert.deepEqual(champs(v.validerTypeActivite(type, true)), ['compendiumCode', 'met']);
  assert.deepEqual(v.validerTypeActivite(type, false), []);
  assert.deepEqual(champs(v.validerTypeActivite({ ...type, nameEn: 'x'.repeat(81), activityCategoryID: '', instructionsFr: 'x'.repeat(2001) }, false)),
    ['nameEn', 'activityCategoryID', 'instructionsFr']);
});

test('fin de blocage facultative, dans le futur (RG06)', () => {
  const maintenant = new Date('2026-12-09T12:00:00Z');
  assert.deepEqual(v.validerFinBlocage('', maintenant), []);
  assert.deepEqual(v.validerFinBlocage('2026-12-15T10:00:00Z', maintenant), []);
  assert.equal(v.validerFinBlocage('2026-12-01T10:00:00Z', maintenant).length, 1);
  assert.equal(v.validerFinBlocage('n importe', maintenant).length, 1);
});

test('plages de dates : ordre, 366 jours au plus pour les statistiques', () => {
  assert.deepEqual(v.validerPlage('', ''), []);
  assert.equal(v.validerPlage('', '', { obligatoire: true }).length, 1);
  assert.equal(v.validerPlage('2026-12-09', '2026-12-01').length, 1);
  assert.deepEqual(v.validerPlage('2025-12-10', '2026-12-09', { maxJours: 366 }), []); // 365 jours d'écart
  assert.equal(v.validerPlage('2025-12-08', '2026-12-09', { maxJours: 366 }).length, 1);
  assert.equal(v.ecartJours('2026-11-01', '2026-11-30'), 29);
});

test('bornes du nombre d’activités', () => {
  assert.deepEqual(v.validerBornesActivites(null, null), []);
  assert.deepEqual(v.validerBornesActivites(2, 5), []);
  assert.deepEqual(champs(v.validerBornesActivites(6, 5)), ['minActivities']);
  assert.deepEqual(champs(v.validerBornesActivites(NaN, null)), ['minActivities']);
});
