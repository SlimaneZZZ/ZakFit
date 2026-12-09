// Pied de tableau de la maquette : « 1 à 10 sur 19 », boutons Précédent et Suivant.

// conteneur : élément vide de la page. allerA(page) recharge la liste.
function rendrePagination(conteneur, metadata, nombreLignes, allerA) {
  const page = metadata ? metadata.page : 1;
  const derniere = dernierePage(metadata);
  const precedent = el('button', { type: 'button', className: 'btn btn-secondaire', texte: 'Précédent', disabled: page <= 1 });
  const suivant = el('button', { type: 'button', className: 'btn btn-secondaire', texte: 'Suivant', disabled: page >= derniere });
  precedent.addEventListener('click', () => allerA(page - 1));
  suivant.addEventListener('click', () => allerA(page + 1));
  conteneur.replaceChildren(
    el('p', { className: 'pagination-resume', texte: resumePagination(metadata, nombreLignes) }),
    precedent,
    suivant
  );
}

// Pendant un chargement : boutons désactivés
function desactiverPagination(conteneur) {
  conteneur.querySelectorAll('button').forEach(bouton => { bouton.disabled = true; });
}
