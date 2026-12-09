// Menu « … » d'une ligne de tableau : bouton accessible au clavier, Échap pour fermer, un seul menu ouvert.

let menuOuvert = null;

function fermerMenuOuvert(rendreFocus = false) {
  if (!menuOuvert) return;
  const { bouton, liste } = menuOuvert;
  liste.hidden = true;
  bouton.setAttribute('aria-expanded', 'false');
  if (rendreFocus) bouton.focus();
  menuOuvert = null;
}

// libelle : nom accessible du bouton (« Actions pour Zak LeBoss »). actions : [{ texte, action, danger }]
function menuActions(libelle, actions) {
  const conteneur = el('div', { className: 'menu' });
  const bouton = el('button', { type: 'button', className: 'menu-bouton', 'aria-haspopup': 'true', 'aria-expanded': 'false', 'aria-label': libelle, title: libelle }, icone('points', 18));
  const liste = el('ul', { className: 'menu-liste', hidden: true });

  actions.forEach(({ texte, action, danger }) => {
    const item = el('button', { type: 'button', className: danger ? 'menu-item menu-item-danger' : 'menu-item', texte });
    item.addEventListener('click', () => {
      fermerMenuOuvert(true);
      action();
    });
    liste.append(el('li', {}, item));
  });

  bouton.addEventListener('click', () => {
    const dejaOuvert = menuOuvert && menuOuvert.bouton === bouton;
    fermerMenuOuvert();
    if (dejaOuvert) return;
    liste.hidden = false;
    bouton.setAttribute('aria-expanded', 'true');
    menuOuvert = { bouton, liste };
    const premier = liste.querySelector('button');
    if (premier) premier.focus();
  });

  // Flèches haut et bas entre les actions, Échap pour refermer
  liste.addEventListener('keydown', evenement => {
    const items = Array.from(liste.querySelectorAll('button'));
    const position = items.indexOf(document.activeElement);
    if (evenement.key === 'Escape') {
      evenement.preventDefault();
      fermerMenuOuvert(true);
    } else if (evenement.key === 'ArrowDown') {
      evenement.preventDefault();
      items[(position + 1) % items.length].focus();
    } else if (evenement.key === 'ArrowUp') {
      evenement.preventDefault();
      items[(position - 1 + items.length) % items.length].focus();
    }
  });

  conteneur.append(bouton, liste);
  return conteneur;
}

// Clic ailleurs ou focus qui sort du menu : on le referme
document.addEventListener('click', evenement => {
  if (menuOuvert && !menuOuvert.bouton.parentElement.contains(evenement.target)) fermerMenuOuvert();
});
document.addEventListener('focusin', evenement => {
  if (menuOuvert && !menuOuvert.bouton.parentElement.contains(evenement.target)) fermerMenuOuvert();
});
