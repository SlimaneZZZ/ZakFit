// Illustrations des aliments (ciqual-<code>) et des types d'activité (activity-<code>), reprises de l'app iOS
// en 96 px. Sans illustration (aliment ajouté au back-office, type sans image) : pictogramme de repli.
// Décoratives : le nom écrit à côté porte le sens.

function tuileIllustration(chemin, repli) {
  const image = el('img', { src: chemin || repli, alt: '', width: 40, height: 40, loading: 'lazy', decoding: 'async' });
  if (chemin) {
    image.addEventListener('error', () => { image.src = repli; }, { once: true });
  }
  return el('span', { className: 'tuile-illustration', 'aria-hidden': 'true' }, image);
}

function illustrationAliment(ciqualCode) {
  return tuileIllustration(ciqualCode ? `../assets/aliments/ciqual-${ciqualCode}.png` : null, '../assets/pictogrammes/picto-meal.png');
}

function illustrationActivite(compendiumCode) {
  return tuileIllustration(compendiumCode ? `../assets/activites/activity-${compendiumCode}.png` : null, '../assets/pictogrammes/picto-activity.png');
}

// Cellule « nom » d'une liste : illustration, nom français et nom anglais en dessous
function celluleNomIllustree(illustration, nom, nomSecondaire) {
  return el('td', { className: 'nom' }, el('div', { className: 'nom-illustre' }, [
    illustration,
    el('div', {}, [nom, el('span', { className: 'secondaire', texte: nomSecondaire || '' })])
  ]));
}
