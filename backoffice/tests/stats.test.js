// Préparation du tableau de bord : node --test backoffice/tests/*.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const s = require('../js/utils/stats.js');

test('plage des n derniers jours, en jours UTC, aujourd’hui compris', () => {
  const maintenant = new Date('2026-12-09T23:30:00Z');
  assert.deepEqual(s.plageDerniersJours(30, maintenant), { from: '2026-11-10', to: '2026-12-09' });
  assert.deepEqual(s.plageDerniersJours(1, maintenant), { from: '2026-12-09', to: '2026-12-09' });
  assert.deepEqual(s.plageDerniersJours(365, maintenant), { from: '2025-12-10', to: '2026-12-09' });
});

test('semaines ISO et étiquettes des périodes', () => {
  assert.equal(s.semaineIso('2026-11-23'), 48);
  assert.equal(s.semaineIso('2026-01-01'), 1);
  assert.equal(s.semaineIso('2027-01-01'), 53);
  assert.equal(s.semaineIso('2024-12-30'), 1);
  assert.equal(s.libellePeriode('2026-11-23', 'week'), 'S48');
  assert.equal(s.libellePeriode('2026-11-23', 'day'), '23/11');
  assert.equal(s.libellePeriode('2026-11-01', 'month'), 'nov. 2026');
});

test('pourcentage : null si le total est nul', () => {
  assert.equal(s.pourcentage(51, 96), 53);
  assert.equal(s.pourcentage(0, 0), null);
});

test('répartition visible : libellés, valeurs et parts', () => {
  const r = s.presenterRepartition({ total: 16, masked: false, groups: [
    { key: '18-29', count: 5, masked: false }, { key: '30-44', count: 6, masked: false }, { key: '45+', count: 5, masked: false }
  ] });
  assert.equal(r.masquee, false);
  assert.deepEqual(r.groupes.map(g => [g.libelle, g.valeur, g.part]), [['18-29 ans', 5, 31], ['30-44 ans', 6, 38], ['45 ans et plus', 5, 31]]);
});

test('groupe masqué (RG47) : jamais présenté comme 0 ; un groupe vide (0) reste affiché', () => {
  const r = s.presenterRepartition({ total: 12, masked: false, groups: [
    { key: 'female', count: null, masked: true }, { key: 'male', count: null, masked: true }
  ] });
  r.groupes.forEach(groupe => {
    assert.equal(groupe.masque, true);
    assert.equal(groupe.valeur, null);
    assert.equal(groupe.part, null);
  });
  const vide = s.presenterRepartition({ total: 9, masked: false, groups: [
    { key: 'lose', count: 0, masked: false }, { key: 'maintain', count: 9, masked: false }, { key: 'gain', count: 0, masked: false }
  ] });
  assert.equal(vide.groupes[0].masque, false);
  assert.equal(vide.groupes[0].valeur, 0);
});

test('répartition entière masquée : total null, tous les groupes masqués', () => {
  const r = s.presenterRepartition({ total: null, masked: true, groups: [{ key: 'female', count: null, masked: true }] });
  assert.equal(r.masquee, true);
  assert.equal(r.total, null);
  assert.equal(r.groupes[0].masque, true);
  assert.equal(s.presenterRepartition(null).masquee, true);
});

test('nombre de consentants : plus grand total non masqué', () => {
  assert.equal(s.totalConsentants({ ageBands: { total: 16, masked: false }, sex: { total: null, masked: true }, goalOrientation: { total: 15, masked: false } }), 16);
  assert.equal(s.totalConsentants({ ageBands: { total: null, masked: true }, sex: { total: null, masked: true }, goalOrientation: { total: null, masked: true } }), null);
});

test('échelle des barres', () => {
  assert.equal(s.maximumSeries([{ meals: 241, activities: 33 }, { meals: 287, activities: 44 }]), 287);
  assert.equal(s.maximumSeries([]), 0);
});
