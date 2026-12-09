// Création d'éléments sans innerHTML : tout texte passe par textContent ou des nœuds texte (contre le XSS).

// el('td', { className: 'nombre' }, ['texte', autreElement]). Les attributs « on… » deviennent des écouteurs.
function el(balise, attributs = {}, enfants = []) {
  const element = document.createElement(balise);
  Object.entries(attributs).forEach(([cle, valeur]) => {
    if (valeur === undefined || valeur === null || valeur === false) return;
    if (cle === 'className') element.className = valeur;
    else if (cle === 'texte') element.textContent = valeur;
    else if (cle.startsWith('on') && typeof valeur === 'function') element.addEventListener(cle.slice(2).toLowerCase(), valeur);
    else if (valeur === true) element.setAttribute(cle, '');
    else element.setAttribute(cle, String(valeur));
  });
  [].concat(enfants).forEach(enfant => {
    if (enfant === null || enfant === undefined || enfant === false) return;
    element.append(enfant instanceof Node ? enfant : String(enfant));
  });
  return element;
}

// Vide un élément
function vider(element) {
  element.replaceChildren();
}

// Ligne unique d'un tableau : chargement, liste vide ou erreur (avec un bouton Réessayer)
function ligneEtat(tbody, colonnes, type, message, reessayer) {
  const cellule = el('td', { colspan: colonnes, className: `table-etat table-etat-${type}` });
  if (type === 'erreur') {
    cellule.append(el('span', { role: 'alert', texte: message }));
    if (reessayer) {
      cellule.append(' ', el('button', { type: 'button', className: 'btn btn-secondaire btn-petit', onclick: reessayer, texte: 'Réessayer' }));
    }
  } else {
    cellule.append(el('span', { texte: message }));
  }
  tbody.replaceChildren(el('tr', {}, cellule));
  annoncer(type === 'chargement' ? message : '');
}

// Annonce discrète aux lecteurs d'écran (zone #annonce, role="status")
function annoncer(texte) {
  const zone = document.getElementById('annonce');
  if (zone) zone.textContent = texte;
}

// Bandeaux de la page : succès (role="status") et erreur (role="alert")
function montrerSucces(texte) {
  montrerBandeau('message-succes', texte);
  montrerBandeau('message-erreur', '');
}

function montrerErreur(texte) {
  montrerBandeau('message-erreur', texte);
  montrerBandeau('message-succes', '');
}

function effacerMessages() {
  montrerBandeau('message-succes', '');
  montrerBandeau('message-erreur', '');
}

function montrerBandeau(id, texte) {
  const zone = document.getElementById(id);
  if (!zone) return;
  zone.textContent = texte;
  zone.hidden = !texte;
}

// Badge de statut de la maquette : point + mot, jamais la couleur seule
function badgeStatut(texte, ton) {
  return el('span', { className: `badge badge-${ton}` }, [el('span', { className: 'badge-point', 'aria-hidden': 'true' }), texte]);
}

// Erreurs d'un formulaire : texte sous chaque champ, aria-invalid, et focus sur le premier champ en erreur
function afficherErreursChamps(formulaire, erreurs) {
  formulaire.querySelectorAll('.champ-message').forEach(zone => { zone.textContent = ''; });
  formulaire.querySelectorAll('[aria-invalid="true"]').forEach(champ => champ.removeAttribute('aria-invalid'));
  let premier = null;
  erreurs.forEach(erreur => {
    const champ = formulaire.querySelector(`[name="${erreur.champ}"]`);
    const zone = formulaire.querySelector(`[data-erreur-pour="${erreur.champ}"]`);
    if (zone) zone.textContent = zone.textContent ? `${zone.textContent} ${erreur.message}` : erreur.message;
    if (champ) {
      champ.setAttribute('aria-invalid', 'true');
      if (!premier) premier = champ;
    }
  });
  // Résumé annoncé par le bandeau d'erreur (role="alert") ; le détail est sous chaque champ
  if (erreurs.length > 0) {
    montrerErreur(erreurs.length > 1
      ? `${erreurs.length} points à corriger : ${erreurs.map(erreur => erreur.message).join(' ')}`
      : erreurs[0].message);
  }
  if (premier) premier.focus();
}

// Appelle fonction au plus une fois toutes les « delai » ms (recherche pendant la saisie)
function differer(fonction, delai = 350) {
  let minuterie = null;
  return (...args) => {
    clearTimeout(minuterie);
    minuterie = setTimeout(() => fonction(...args), delai);
  };
}

// Message de succès à montrer sur la page suivante (après un ajout, par exemple)
function retenirSucces(texte) {
  sessionStorage.setItem('zakfit.succes', texte);
}

function montrerSuccesRetenu() {
  const texte = sessionStorage.getItem('zakfit.succes');
  sessionStorage.removeItem('zakfit.succes');
  if (texte) montrerSucces(texte);
}

// Paramètre ?id= de l'adresse (formulaires de modification)
function idDansAdresse() {
  return new URLSearchParams(window.location.search).get('id');
}

// Petits écrans : les tableaux passent en cartes (base.css). Chaque cellule reçoit le titre de sa colonne
// (data-label), affiché devant sa valeur ; relancé à chaque nouvel affichage des lignes.
function etiqueterCellules(table) {
  const titres = [...table.querySelectorAll('thead th')].map(th => th.textContent.trim());
  table.querySelectorAll('tbody tr').forEach(ligne => {
    [...ligne.children].forEach((cellule, index) => {
      if (titres[index] && !cellule.hasAttribute('colspan')) cellule.dataset.label = titres[index];
    });
  });
}

if (typeof document !== 'undefined') {
  document.addEventListener('DOMContentLoaded', () => {
    document.querySelectorAll('table.tableau').forEach(table => {
      etiqueterCellules(table);
      table.tBodies.length && new MutationObserver(() => etiqueterCellules(table)).observe(table.tBodies[0], { childList: true });
    });
  });
}
