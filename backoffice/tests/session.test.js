// Session : jeton seulement dans sessionStorage, rien gardé d'autre que l'identifiant et le nom.
// node --test backoffice/tests/*.test.js
const test = require('node:test');
const assert = require('node:assert/strict');

// Faux sessionStorage (le module ne touche au navigateur qu'à l'appel de ses fonctions)
class FauxStockage {
  constructor() { this.donnees = new Map(); }
  getItem(cle) { return this.donnees.has(cle) ? this.donnees.get(cle) : null; }
  setItem(cle, valeur) { this.donnees.set(cle, String(valeur)); }
  removeItem(cle) { this.donnees.delete(cle); }
}
globalThis.sessionStorage = new FauxStockage();
const session = require('../js/services/session.js');

const reponse = {
  token: 'jeton-de-test',
  expiresAt: '2026-12-16T09:00:00Z',
  user: { id: 'u1', firstName: 'Ada', lastName: 'Admin', email: 'ada@example.com', role: 'admin', status: 'active' }
};

test('ouvrir une session garde le jeton, l’expiration et le nom, sans email', () => {
  session.ouvrirSession(reponse);
  assert.equal(session.getToken(), 'jeton-de-test');
  assert.deepEqual(session.adminConnecte(), { id: 'u1', firstName: 'Ada', lastName: 'Admin' });
  assert.ok(![...sessionStorage.donnees.values()].some(valeur => valeur.includes('ada@example.com')));
});

test('session valide jusqu’à expiresAt', () => {
  session.ouvrirSession(reponse);
  assert.equal(session.sessionValide(Date.parse('2026-12-10T00:00:00Z')), true);
  assert.equal(session.sessionValide(Date.parse('2026-12-16T09:00:01Z')), false);
});

test('fermer la session efface tout', () => {
  session.ouvrirSession(reponse);
  session.fermerSession();
  assert.equal(session.getToken(), null);
  assert.equal(session.adminConnecte(), null);
  assert.equal(session.sessionValide(Date.parse('2026-12-10T00:00:00Z')), false);
});

test('message de connexion lu une seule fois', () => {
  sessionStorage.setItem('zakfit.messageConnexion', 'Session expirée.');
  assert.equal(session.lireMessageConnexion(), 'Session expirée.');
  assert.equal(session.lireMessageConnexion(), null);
});
