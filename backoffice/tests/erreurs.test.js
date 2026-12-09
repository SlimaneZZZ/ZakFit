// Lecture des erreurs de l'API : node --test backoffice/tests/*.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const { lireErreur, ErreurApi, MESSAGE_RESEAU, MESSAGE_SESSION } = require('../js/utils/erreurs.js');

test('réseau : message dédié, pas de retour à la connexion', () => {
  const erreur = lireErreur(0, null);
  assert.equal(erreur.message, MESSAGE_RESEAU);
  assert.equal(erreur.reseau, true);
  assert.equal(erreur.renvoieALaConnexion, false);
});

test('401 : retour à la connexion avec le message de l’API, ou un message par défaut', () => {
  assert.deepEqual(
    [lireErreur(401, { error: true, reason: 'Session expirée. Reconnecte-toi.' }).message, lireErreur(401, { error: true, reason: 'x' }).renvoieALaConnexion],
    ['Session expirée. Reconnecte-toi.', true]
  );
  assert.equal(lireErreur(401, null).message, MESSAGE_SESSION);
});

test('403 de compte : le code décide, jamais le texte', () => {
  for (const code of ['account_blocked', 'account_suspended', 'admin_only']) {
    const erreur = lireErreur(403, { error: true, reason: 'Accès refusé.', code });
    assert.equal(erreur.renvoieALaConnexion, true, code);
    assert.equal(erreur.code, code);
  }
  // 403 sans code d'accès (aliment de base modifié depuis l'app) : reste sur la page
  const autre = lireErreur(403, { error: true, reason: 'Un aliment de base ne se modifie pas ici.' });
  assert.equal(autre.renvoieALaConnexion, false);
  assert.equal(autre.message, 'Un aliment de base ne se modifie pas ici.');
});

test('409 : le refus de l’API est affiché tel quel', () => {
  const erreur = lireErreur(409, { error: true, reason: 'Tu ne peux pas changer ton propre statut.' });
  assert.equal(erreur.message, 'Tu ne peux pas changer ton propre statut.');
  assert.equal(erreur.renvoieALaConnexion, false);
});

test('corps illisible ou raison vide : message générique avec le statut', () => {
  assert.match(lireErreur(500, null).message, /500/);
  assert.match(lireErreur(400, { reason: '   ' }).message, /400/);
  assert.match(lireErreur(400, { reason: 42 }).message, /400/);
});

test('ErreurApi garde le statut et le code', () => {
  const erreur = new ErreurApi(lireErreur(409, { reason: 'Conflit.' }));
  assert.ok(erreur instanceof Error);
  assert.equal(erreur.message, 'Conflit.');
  assert.equal(erreur.statut, 409);
});
