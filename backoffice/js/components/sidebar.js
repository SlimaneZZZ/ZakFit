// Menu latéral de la maquette (composant Sidebar), construit pour chaque page protégée.
// <aside id="sidebar" data-actif="utilisateurs"> : l'entrée active porte aria-current="page".

const ENTREES_MENU = [
  { cle: 'tableau', texte: 'Tableau de bord', page: 'TableauDeBord.html', icone: 'tableau' },
  { cle: 'utilisateurs', texte: 'Utilisateurs', page: 'Utilisateurs.html', icone: 'utilisateurs' },
  { cle: 'aliments', texte: 'Aliments', page: 'Aliments.html', icone: 'aliments' },
  { cle: 'types', texte: "Types d'activité", page: 'TypesActivite.html', icone: 'activites' },
  { cle: 'journal', texte: 'Journal des actions', page: 'Journal.html', icone: 'journal' }
];

function construireSidebar() {
  const aside = document.getElementById('sidebar');
  if (!aside) return;
  const actif = aside.dataset.actif;
  const admin = adminConnecte();
  const nom = admin ? `${admin.firstName} ${admin.lastName}` : 'Administrateur';

  const liens = ENTREES_MENU.map(entree => el('li', {}, el('a', {
    href: entree.page,
    className: entree.cle === actif ? 'nav-item nav-item-actif' : 'nav-item',
    'aria-current': entree.cle === actif ? 'page' : null
  }, [icone(entree.icone, 18), el('span', { texte: entree.texte })])));

  const deconnexion = el('button', { type: 'button', className: 'lien-deconnexion', texte: 'Se déconnecter' });
  deconnexion.addEventListener('click', () => deconnecter());

  aside.replaceChildren(
    el('img', { className: 'sidebar-logo', src: '../assets/logo.png', alt: 'ZakFit' }),
    el('p', { className: 'sidebar-section', id: 'sidebar-titre', texte: 'Administration' }),
    el('nav', { 'aria-labelledby': 'sidebar-titre' }, el('ul', { className: 'nav-liste' }, liens)),
    el('div', { className: 'sidebar-compte' }, [
      el('span', { className: 'avatar' }, icone('personne', 18)),
      el('div', { className: 'compte-texte' }, [
        el('span', { className: 'compte-nom', texte: nom }),
        el('span', { className: 'compte-role', texte: 'Administrateur' }),
        deconnexion
      ])
    ])
  );
}

document.addEventListener('DOMContentLoaded', construireSidebar);
