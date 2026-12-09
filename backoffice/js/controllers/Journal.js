// Journal des actions d'administration (RG48) : GET /backoffice/admin-actions, paginé, en lecture seule.

const COLONNES_JOURNAL = 5;
const etatJournal = { page: 1 };
let numeroRequeteJournal = 0;

document.addEventListener('DOMContentLoaded', () => {
  const formulaire = document.getElementById('filtres');
  formulaire.addEventListener('submit', evenement => {
    evenement.preventDefault();
    rechargerJournal();
  });
  formulaire.addEventListener('change', rechargerJournal);
  formulaire.addEventListener('reset', () => setTimeout(rechargerJournal, 0));
  chargerJournal();
});

function valeurFiltre(nom) {
  return document.getElementById('filtres').elements.namedItem(nom).value;
}

function rechargerJournal() {
  etatJournal.page = 1;
  chargerJournal();
}

async function chargerJournal() {
  const tbody = document.getElementById('lignes');
  const pagination = document.getElementById('pagination');
  const filtres = { action: valeurFiltre('action'), targetKind: valeurFiltre('targetKind'), from: valeurFiltre('from'), to: valeurFiltre('to') };
  const erreurs = validerPlage(filtres.from, filtres.to);
  document.getElementById('aide-filtres').textContent = erreurs.map(erreur => erreur.message).join(' ');
  if (erreurs.length > 0) return;

  const numero = ++numeroRequeteJournal;
  ligneEtat(tbody, COLONNES_JOURNAL, 'chargement', 'Chargement du journal…');
  desactiverPagination(pagination);
  try {
    const page = await appelApi(cheminJournal(filtres, etatJournal.page));
    if (numero !== numeroRequeteJournal) return;
    const total = page.metadata.total;
    document.getElementById('compte-total').textContent = `${total} ${total > 1 ? 'actions' : 'action'}.`;
    rendrePagination(pagination, page.metadata, page.items.length, numeroPage => {
      etatJournal.page = numeroPage;
      chargerJournal();
    });
    if (page.items.length === 0) {
      ligneEtat(tbody, COLONNES_JOURNAL, 'vide', 'Aucune action ne correspond à ces filtres.');
      return;
    }
    tbody.replaceChildren(...page.items.map(ligneJournal));
    annoncer(`${resumePagination(page.metadata, page.items.length)} actions affichées.`);
  } catch (erreur) {
    if (numero !== numeroRequeteJournal) return;
    ligneEtat(tbody, COLONNES_JOURNAL, 'erreur', erreur.message, chargerJournal);
    pagination.replaceChildren();
  }
}

function ligneJournal(action) {
  return el('tr', {}, [
    el('td', { texte: formatDateHeure(action.performedAt) }),
    el('td', { texte: `${action.adminFirstName} ${action.adminLastName}` }),
    el('td', { texte: libelle(LIBELLES_ACTION, action.action) }),
    el('td', { texte: libelle(LIBELLES_CIBLE, action.targetKind) }),
    el('td', { className: 'identifiant', texte: action.targetID })
  ]);
}
