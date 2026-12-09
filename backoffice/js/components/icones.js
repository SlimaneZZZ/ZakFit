// Icônes au trait, dessinées en SVG par le DOM (sans innerHTML). Équivalents des SF Symbols de la maquette.

const ESPACE_SVG = 'http://www.w3.org/2000/svg';

const ICONES = {
  tableau: ['M4 4h6v6H4z', 'M14 4h6v6h-6z', 'M4 14h6v6H4z', 'M14 14h6v6h-6z'],
  utilisateurs: ['M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z', 'M2 21v-1a6 6 0 0 1 12 0v1', 'M16 3.5a4 4 0 0 1 0 7', 'M22 21v-1a6 6 0 0 0-4-5.6'],
  aliments: ['M7 2v20', 'M4 2v6a3 3 0 0 0 6 0V2', 'M17 22V2c-2 1-3 4-3 8h3'],
  activites: ['M6 8v8', 'M3 10v4', 'M18 8v8', 'M21 10v4', 'M6 12h12'],
  journal: ['M8 6h13', 'M8 12h13', 'M8 18h13', 'M3 6h.01', 'M3 12h.01', 'M3 18h.01'],
  personne: ['M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8z', 'M4 21v-1a8 8 0 0 1 16 0v1'],
  points: ['M5 12h.01', 'M12 12h.01', 'M19 12h.01'],
  poubelle: ['M3 6h18', 'M8 6V4h8v2', 'M19 6l-1 14H6L5 6'],
  alerte: ['M12 3 2 21h20L12 3z', 'M12 10v4', 'M12 17h.01'],
  info: ['M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z', 'M12 8h.01', 'M12 12v4'],
  plus: ['M12 5v14', 'M5 12h14'],
  cadenas: ['M6 11h12v10H6z', 'M8 11V7a4 4 0 0 1 8 0v4']
};

// Icône décorative (aria-hidden) : icone('poubelle', 18)
function icone(nom, taille = 18) {
  const svg = document.createElementNS(ESPACE_SVG, 'svg');
  const attributs = {
    width: taille, height: taille, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor',
    'stroke-width': nom === 'points' ? 3 : 2, 'stroke-linecap': 'round', 'stroke-linejoin': 'round',
    'aria-hidden': 'true', focusable: 'false'
  };
  Object.entries(attributs).forEach(([cle, valeur]) => svg.setAttribute(cle, String(valeur)));
  (ICONES[nom] || []).forEach(trace => {
    const chemin = document.createElementNS(ESPACE_SVG, 'path');
    chemin.setAttribute('d', trace);
    svg.append(chemin);
  });
  return svg;
}
