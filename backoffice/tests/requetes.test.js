// Construction des requêtes : node --test backoffice/tests/*.test.js
process.env.TZ = 'Europe/Paris';
const test = require('node:test');
const assert = require('node:assert/strict');
const r = require('../js/utils/requetes.js');

const parametres = chemin => Object.fromEntries(new URL(chemin, 'http://api').searchParams);

test('paramètres vides ignorés, valeurs encodées', () => {
  assert.equal(r.construireChemin('/backoffice/users', { search: '', status: null, page: 1 }), '/backoffice/users?page=1');
  assert.equal(r.construireChemin('/backoffice/foods', {}), '/backoffice/foods');
  assert.equal(parametres(r.construireChemin('/x', { search: ' Zak & co ' })).search, 'Zak & co');
  assert.equal(r.segment('../admin?x=1'), '..%2Fadmin%3Fx%3D1');
});

test('utilisateurs : filtres, tri de la liste blanche, ordre, pagination', () => {
  const chemin = r.cheminUtilisateurs({ search: 'zak', status: 'blocked', goalReached: 'true', minActivities: '3', sort: 'lastLoginAt', order: 'asc' }, 2);
  assert.ok(chemin.startsWith('/backoffice/users?'));
  assert.deepEqual(parametres(chemin), { search: 'zak', status: 'blocked', goalReached: 'true', minActivities: '3', sort: 'lastLoginAt', order: 'asc', page: '2', per: '10' });
  // Tri hors liste blanche : celui par défaut
  assert.equal(parametres(r.cheminUtilisateurs({ sort: 'password_hash' }, 1)).sort, 'createdAt');
  assert.equal(parametres(r.cheminUtilisateurs({ order: 'n importe' }, 1)).order, 'desc');
});

test('aliments, types et journal', () => {
  assert.deepEqual(parametres(r.cheminAliments({ archived: 'all', foodGroupID: 'g1' }, 3)), { foodGroupID: 'g1', archived: 'all', lang: 'fr', page: '3', per: '10' });
  assert.deepEqual(parametres(r.cheminTypesActivite({ search: 'course', archived: 'false' }, 1)), { search: 'course', archived: 'false', lang: 'fr', page: '1', per: '10' });
  assert.deepEqual(parametres(r.cheminJournal({ action: 'block', targetKind: 'user', from: '2026-12-01', to: '' }, 1)), { action: 'block', targetKind: 'user', from: '2026-12-01', page: '1', per: '10' });
  assert.equal(r.cheminStats({ from: '2026-11-01', to: '2026-11-30' }, 'week'), '/backoffice/stats?from=2026-11-01&to=2026-11-30&granularity=week');
});

test('statut : blockedUntil seulement pour un blocage daté, instant UTC sans millisecondes', () => {
  assert.deepEqual(r.corpsStatut('suspended', '2026-12-15T10:00'), { status: 'suspended' });
  assert.deepEqual(r.corpsStatut('blocked', ''), { status: 'blocked' });
  // 15/12 à 10 h à Paris = 9 h UTC
  assert.deepEqual(r.corpsStatut('blocked', '2026-12-15T10:00'), { status: 'blocked', blockedUntil: '2026-12-15T09:00:00Z' });
  assert.equal(r.instantIso(new Date(Date.UTC(2026, 11, 15, 9, 30, 12, 345))), '2026-12-15T09:30:12Z');
});

test('aliment : noms nettoyés, booléens, allergènes sans doublon', () => {
  const corps = r.corpsAliment({
    nameFr: ' Pain ', nameEn: 'Bread ', foodGroupID: 'g', kcal100g: 257, protein100g: 8, carbs100g: 41.8, fat100g: 4.1,
    fiber100g: null, alcohol100g: null, containsMeat: false, labelsVerified: true, allergenIDs: ['a', 'a', 'b']
  });
  assert.equal(corps.nameFr, 'Pain');
  assert.equal(corps.nameEn, 'Bread');
  assert.equal(corps.fiber100g, null);
  assert.equal(corps.containsPork, false);
  assert.equal(corps.labelsVerified, true);
  assert.deepEqual(corps.allergenIDs, ['a', 'b']);
  assert.ok(!('isArchived' in corps));
});

test('unité : provenance vide → null', () => {
  assert.deepEqual(r.corpsUnite({ labelFr: ' 1 tranche ', labelEn: '1 slice', grams: 30, provenance: '  ' }), { labelFr: '1 tranche', labelEn: '1 slice', grams: 30, provenance: null });
});

test('type d’activité : difficulté vide → null à la création ; jamais de MET ni de code en modification (RG29)', () => {
  const valeurs = {
    compendiumCode: '15535', nameFr: 'Escalade', nameEn: 'Climbing', met: 5.8, metTexte: '5,8', difficulty: '',
    instructionsFr: '  ', instructionsEn: 'Warm up.', activityCategoryID: 'c', muscleGroupIDs: ['m', 'm']
  };
  const creation = r.corpsCreationType(valeurs);
  assert.equal(creation.difficulty, null);
  assert.equal(creation.instructionsFr, null);
  assert.equal(creation.met, 5.8);
  assert.deepEqual(creation.muscleGroupIDs, ['m']);

  const modification = r.corpsModificationType({ ...valeurs, difficulty: 'hard' });
  assert.ok(!('met' in modification));
  assert.ok(!('compendiumCode' in modification));
  assert.equal(modification.difficulty, 'hard');
  assert.ok(!('difficulty' in r.corpsModificationType(valeurs)));
});
