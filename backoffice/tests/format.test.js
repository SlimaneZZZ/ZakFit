// Formatage : node --test backoffice/tests/*.test.js
process.env.TZ = 'Europe/Paris';
const test = require('node:test');
const assert = require('node:assert/strict');
const f = require('../js/utils/format.js');

// Espaces insécables de fr-FR ramenées à des espaces simples pour comparer
const simple = texte => texte.replace(/[  ]/g, ' ');

test('dates : instant UTC affiché dans le fuseau du navigateur', () => {
  assert.equal(f.formatDate('2026-11-27T23:30:00Z'), '28/11/2026');
  assert.equal(f.formatDateHeure('2026-11-26T15:02:00Z'), '26/11/2026 16:02');
  assert.equal(f.formatDate(null), '—');
  assert.equal(f.formatDate('pas une date'), '—');
});

test('jour local sans fuseau', () => {
  assert.equal(f.formatJour('2026-12-15'), '15/12/2026');
  assert.equal(f.formatJour('15/12/2026'), '—');
});

test('nombres à la française', () => {
  assert.equal(simple(f.formatNombre(1167)), '1 167');
  assert.equal(f.formatNombre(8.46, 1), '8,5');
  assert.equal(f.formatNombre(null), '—');
  assert.equal(f.formatNombre('abc'), '—');
  assert.equal(f.formatValeur(0.023), '0,023');
  assert.equal(f.formatValeur(30), '30');
  assert.equal(f.versChamp(8.5), '8,5');
  assert.equal(f.versChamp(null), '');
});

test('libellés des listes de l’API, valeur inconnue affichée telle quelle', () => {
  assert.equal(f.libelle(f.LIBELLES_STATUT, 'blocked'), 'Bloqué');
  assert.equal(f.libelle(f.LIBELLES_ACTION, 'delete_user'), 'Suppression de compte');
  assert.equal(f.libelle(f.LIBELLES_CIBLE, 'activity_type'), "Type d'activité");
  assert.equal(f.libelle(f.LIBELLES_STATUT, 'inconnu'), 'inconnu');
  assert.equal(f.libelle(f.LIBELLES_STATUT, 'toString'), 'toString');
});

test('objectifs définis comme dans la maquette, sans valeur calculée (RG45)', () => {
  const objectif = { metric: 'minutes', period: 'week', activityCategoryID: null, activityCategoryCode: 'cardio', targetValue: 150 };
  assert.equal(f.resumeObjectifs({ calorieGoalMode: 'computed', activityGoals: [objectif, objectif] }), "Calculé · 2 d'activité");
  assert.equal(f.resumeObjectifs({ calorieGoalMode: 'manual', activityGoals: [] }), 'Saisi · aucun');
  assert.equal(f.resumeObjectifs({ calorieGoalMode: null, activityGoals: [] }), 'Non défini · aucun');
  assert.equal(f.detailObjectifActivite(objectif), '150 minutes par semaine (cardio)');
});

test('pagination : « 1 à 10 sur 19 » et dernière page', () => {
  assert.equal(f.resumePagination({ page: 1, per: 10, total: 19 }, 10), '1 à 10 sur 19');
  assert.equal(f.resumePagination({ page: 2, per: 10, total: 19 }, 9), '11 à 19 sur 19');
  assert.equal(f.resumePagination({ page: 1, per: 10, total: 0 }, 0), 'Aucun résultat');
  assert.equal(f.dernierePage({ page: 1, per: 10, total: 19 }), 2);
  assert.equal(f.dernierePage({ page: 1, per: 10, total: 0 }), 1);
});
