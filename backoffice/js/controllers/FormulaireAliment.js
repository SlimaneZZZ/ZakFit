// Ajout et modification d'un aliment de base (UC34), désarchivage, unités ajoutées et retirées (RG20, RG46).
// Les contrôles reprennent ceux de l'API (RG18 à RG21) ; l'API reste juge et ses refus s'affichent tels quels.

const idAliment = idDansAdresse();
let alimentCourant = null;

document.addEventListener('DOMContentLoaded', () => {
  montrerSuccesRetenu();
  if (idAliment) {
    document.getElementById('titre').textContent = 'Modifier un aliment';
    document.getElementById('fil-page').textContent = 'Modifier';
  }
  const formulaire = document.getElementById('formulaire-aliment');
  formulaire.addEventListener('submit', enregistrerAliment);
  formulaire.addEventListener('input', majIndicationEnergie);
  document.getElementById('formulaire-unite').addEventListener('submit', ajouterUnite);
  chargerFormulaireAliment();
});

// GET /appios/food-groups, GET /appios/allergens, puis GET /backoffice/foods/{foodID} en modification
async function chargerFormulaireAliment() {
  const chargement = document.getElementById('chargement');
  chargement.hidden = false;
  chargement.replaceChildren('Chargement…');
  try {
    const [groupes, allergenes] = await Promise.all([appelApi('/appios/food-groups'), appelApi('/appios/allergens')]);
    remplirListes(groupes, allergenes);
    if (idAliment) {
      alimentCourant = await appelApi(`/backoffice/foods/${segment(idAliment)}`);
      remplirFormulaireAliment(alimentCourant);
    }
    chargement.hidden = true;
    document.getElementById('formulaire-aliment').hidden = false;
    majIndicationEnergie();
  } catch (erreur) {
    chargement.replaceChildren(
      el('span', { role: 'alert', className: 'champ-message', texte: erreur.message }), ' ',
      el('button', { type: 'button', className: 'btn btn-secondaire btn-petit', onclick: chargerFormulaireAliment, texte: 'Réessayer' })
    );
  }
}

function remplirListes(groupes, allergenes) {
  const select = document.getElementById('foodGroupID');
  select.replaceChildren(el('option', { value: '', texte: 'Choisir un groupe' }),
    ...groupes.map(groupe => el('option', { value: groupe.id, texte: groupe.nameFr })));
  document.getElementById('allergenes').replaceChildren(...allergenes.map(allergene => el('label', { className: 'case' }, [
    el('input', { type: 'checkbox', name: 'allergenIDs', value: allergene.id }),
    allergene.nameFr
  ])));
}

function champAliment(nom) {
  return document.getElementById('formulaire-aliment').elements.namedItem(nom);
}

function remplirFormulaireAliment(aliment) {
  champAliment('nameFr').value = aliment.nameFr;
  champAliment('nameEn').value = aliment.nameEn || '';
  champAliment('foodGroupID').value = aliment.foodGroup ? aliment.foodGroup.id : '';
  ['kcal100g', 'protein100g', 'carbs100g', 'fat100g', 'fiber100g', 'alcohol100g'].forEach(nom => {
    champAliment(nom).value = versChamp(aliment[nom]);
  });
  ['containsMeat', 'containsPork', 'containsAnimalProduct', 'containsAlcohol', 'labelsVerified'].forEach(nom => {
    champAliment(nom).checked = Boolean(aliment[nom]);
  });
  const coches = new Set((aliment.allergens || []).map(allergene => allergene.id));
  document.querySelectorAll('input[name="allergenIDs"]').forEach(caseACocher => {
    caseACocher.checked = coches.has(caseACocher.value);
  });
  afficherEtatAliment(aliment);
  afficherUnites(aliment.portions || []);
  document.getElementById('section-unites').hidden = false;
}

// Statut, code CIQUAL et désarchivage
function afficherEtatAliment(aliment) {
  const zone = document.getElementById('etat-aliment');
  const elements = [
    illustrationAliment(aliment.ciqualCode),
    aliment.isArchived ? badgeStatut('Archivé', 'neutre') : badgeStatut('Actif', 'succes'),
    el('span', { texte: aliment.ciqualCode ? `Code CIQUAL ${aliment.ciqualCode}` : 'Ajouté par un administrateur' }),
    el('span', { texte: `Créé le ${formatDate(aliment.createdAt)}` })
  ];
  if (aliment.isArchived) {
    elements.push(el('button', { type: 'button', className: 'btn btn-secondaire btn-petit', onclick: desarchiverAlimentCourant, texte: 'Désarchiver' }));
  }
  zone.replaceChildren(...elements);
  zone.hidden = false;
}

function lireValeursAliment() {
  return {
    nameFr: champAliment('nameFr').value,
    nameEn: champAliment('nameEn').value,
    foodGroupID: champAliment('foodGroupID').value,
    kcal100g: lireNombre(champAliment('kcal100g').value),
    protein100g: lireNombre(champAliment('protein100g').value),
    carbs100g: lireNombre(champAliment('carbs100g').value),
    fat100g: lireNombre(champAliment('fat100g').value),
    fiber100g: lireNombre(champAliment('fiber100g').value),
    alcohol100g: lireNombre(champAliment('alcohol100g').value),
    containsMeat: champAliment('containsMeat').checked,
    containsPork: champAliment('containsPork').checked,
    containsAnimalProduct: champAliment('containsAnimalProduct').checked,
    containsAlcohol: champAliment('containsAlcohol').checked,
    labelsVerified: champAliment('labelsVerified').checked,
    allergenIDs: Array.from(document.querySelectorAll('input[name="allergenIDs"]:checked')).map(caseACocher => caseACocher.value)
  };
}

// Énergie calculée avec les coefficients du règlement, pour aider la saisie (RG18)
function majIndicationEnergie() {
  const valeurs = lireValeursAliment();
  const zone = document.getElementById('indication-energie');
  const macros = [valeurs.protein100g, valeurs.carbs100g, valeurs.fat100g];
  if (macros.some(valeur => typeof valeur !== 'number' || Number.isNaN(valeur))) {
    zone.textContent = 'Énergie calculée : saisissez protéines, glucides et lipides.';
    return;
  }
  const calculee = energieCalculee({ ...valeurs, fiber100g: valeurs.fiber100g || 0, alcohol100g: valeurs.alcohol100g || 0 });
  const tolerance = typeof valeurs.kcal100g === 'number' && !Number.isNaN(valeurs.kcal100g) ? Math.max(20, valeurs.kcal100g * 0.2) : 20;
  zone.textContent = `Énergie calculée : ${formatNombre(calculee, 0)} kcal (écart toléré avec l'énergie déclarée : ${formatNombre(tolerance, 0)} kcal).`;
}

// POST /backoffice/foods ou PATCH /backoffice/foods/{foodID}
async function enregistrerAliment(evenement) {
  evenement.preventDefault();
  effacerMessages();
  const formulaire = document.getElementById('formulaire-aliment');
  const valeurs = lireValeursAliment();
  const erreurs = validerAliment(valeurs);
  afficherErreursChamps(formulaire, erreurs);
  if (erreurs.length > 0) return;

  const bouton = document.getElementById('bouton-enregistrer');
  bouton.disabled = true;
  try {
    if (idAliment) {
      alimentCourant = await appelApi(`/backoffice/foods/${segment(idAliment)}`, { methode: 'PATCH', corps: corpsAliment(valeurs) });
      remplirFormulaireAliment(alimentCourant);
      montrerSucces(`« ${alimentCourant.nameFr} » est modifié. Les repas passés gardent leurs valeurs.`);
    } else {
      const cree = await appelApi('/backoffice/foods', { methode: 'POST', corps: corpsAliment(valeurs) });
      retenirSucces(`« ${cree.nameFr} » est ajouté. Vous pouvez maintenant lui ajouter des unités.`);
      window.location.href = `FormulaireAliment.html?id=${encodeURIComponent(cree.id)}`;
    }
  } catch (erreur) {
    montrerErreur(erreur.message);
  } finally {
    bouton.disabled = false;
  }
}

// PATCH /backoffice/foods/{foodID} { isArchived: false }
async function desarchiverAlimentCourant() {
  effacerMessages();
  try {
    alimentCourant = await appelApi(`/backoffice/foods/${segment(idAliment)}`, { methode: 'PATCH', corps: { isArchived: false } });
    afficherEtatAliment(alimentCourant);
    montrerSucces(`« ${alimentCourant.nameFr} » est désarchivé : il est de nouveau proposé.`);
  } catch (erreur) {
    montrerErreur(erreur.message);
  }
}

// ---------- Unités ----------

function afficherUnites(unites) {
  const tbody = document.getElementById('lignes-unites');
  if (unites.length === 0) {
    ligneEtat(tbody, 5, 'vide', 'Aucune unité : la quantité se saisit en grammes.');
    return;
  }
  tbody.replaceChildren(...unites.map(unite => el('tr', {}, [
    el('td', { texte: unite.labelFr }),
    el('td', { texte: unite.labelEn || '—' }),
    el('td', { className: 'nombre', texte: formatValeur(unite.grams) }),
    el('td', { texte: unite.provenance || '—' }),
    el('td', { className: 'colonne-actions' }, el('button', {
      type: 'button',
      className: 'btn btn-danger btn-petit',
      'aria-label': `Retirer l'unité ${unite.labelFr}`,
      onclick: () => retirerUnite(unite),
      texte: 'Retirer'
    }))
  ])));
}

// Relit l'aliment après un changement d'unité
async function relireAliment() {
  alimentCourant = await appelApi(`/backoffice/foods/${segment(idAliment)}`);
  afficherEtatAliment(alimentCourant);
  afficherUnites(alimentCourant.portions || []);
}

// POST /backoffice/foods/{foodID}/portions
async function ajouterUnite(evenement) {
  evenement.preventDefault();
  effacerMessages();
  const formulaire = document.getElementById('formulaire-unite');
  const champ = nom => formulaire.elements.namedItem(nom).value;
  const valeurs = { labelFr: champ('labelFr'), labelEn: champ('labelEn'), grams: lireNombre(champ('grams')), provenance: champ('provenance') };
  const erreurs = validerUnite(valeurs);
  afficherErreursChamps(formulaire, erreurs);
  if (erreurs.length > 0) return;
  // Bouton désactivé pendant l'envoi : un double clic ne crée pas deux unités
  const bouton = formulaire.querySelector('button[type="submit"]');
  if (bouton.disabled) return;
  bouton.disabled = true;
  try {
    const unite = await appelApi(`/backoffice/foods/${segment(idAliment)}/portions`, { methode: 'POST', corps: corpsUnite(valeurs) });
    formulaire.reset();
    await relireAliment();
    montrerSucces(`Unité « ${unite.labelFr} » ajoutée.`);
  } catch (erreur) {
    montrerErreur(erreur.message);
  } finally {
    bouton.disabled = false;
  }
}

// DELETE /backoffice/foods/{foodID}/portions/{foodPortionID} : 409 si l'unité est utilisée
async function retirerUnite(unite) {
  const ok = await confirmer({
    titre: `Retirer l'unité « ${unite.labelFr} » ?`,
    texte: "Une unité déjà utilisée dans un repas ou un favori ne se retire pas : l'API le refusera.",
    boutonConfirmer: 'Retirer',
    danger: true
  });
  if (!ok) return;
  effacerMessages();
  try {
    await appelApi(`/backoffice/foods/${segment(idAliment)}/portions/${segment(unite.id)}`, { methode: 'DELETE' });
    await relireAliment();
    montrerSucces(`Unité « ${unite.labelFr} » retirée.`);
  } catch (erreur) {
    await afficherAlerte(erreur.message);
  }
}
