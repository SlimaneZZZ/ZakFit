// Ajout et modification d'un type d'activité (UC35), désarchivage.
// Le code et le MET du Compendium se saisissent à la création, puis ne se modifient plus (RG29) :
// en modification, leurs champs sont désactivés et le PATCH ne les envoie jamais.

const idType = idDansAdresse();
let typeCourant = null;

document.addEventListener('DOMContentLoaded', () => {
  montrerSuccesRetenu();
  if (idType) {
    document.getElementById('titre').textContent = "Modifier un type d'activité";
    document.getElementById('fil-page').textContent = 'Modifier';
    preparerModeModification();
  }
  document.getElementById('formulaire-type').addEventListener('submit', enregistrerType);
  chargerFormulaireType();
});

function champType(nom) {
  return document.getElementById('formulaire-type').elements.namedItem(nom);
}

// Code et MET en lecture seule ; la difficulté choisie remplace « tirée du MET »
function preparerModeModification() {
  ['compendiumCode', 'met'].forEach(nom => {
    champType(nom).disabled = true;
  });
  document.getElementById('aide-code').textContent = 'Non modifiable après la création.';
  document.getElementById('aide-met').textContent = "Non modifiable après la création (conditions d'usage du Compendium).";
  document.getElementById('option-difficulte-auto').remove();
}

// GET /appios/activity-categories, GET /appios/muscle-groups, puis GET /backoffice/activity-types/{id}
async function chargerFormulaireType() {
  const chargement = document.getElementById('chargement');
  chargement.hidden = false;
  chargement.replaceChildren('Chargement…');
  try {
    const [categories, groupes] = await Promise.all([appelApi('/appios/activity-categories'), appelApi('/appios/muscle-groups')]);
    const select = champType('activityCategoryID');
    select.replaceChildren(el('option', { value: '', texte: 'Choisir une catégorie' }),
      ...categories.map(categorie => el('option', { value: categorie.id, texte: categorie.nameFr })));
    document.getElementById('groupes-musculaires').replaceChildren(...groupes.map(groupe => el('label', { className: 'case' }, [
      el('input', { type: 'checkbox', name: 'muscleGroupIDs', value: groupe.id }),
      groupe.nameFr
    ])));
    if (idType) {
      typeCourant = await appelApi(`/backoffice/activity-types/${segment(idType)}`);
      remplirFormulaireType(typeCourant);
    }
    chargement.hidden = true;
    document.getElementById('formulaire-type').hidden = false;
  } catch (erreur) {
    chargement.replaceChildren(
      el('span', { role: 'alert', className: 'champ-message', texte: erreur.message }), ' ',
      el('button', { type: 'button', className: 'btn btn-secondaire btn-petit', onclick: chargerFormulaireType, texte: 'Réessayer' })
    );
  }
}

function remplirFormulaireType(type) {
  champType('compendiumCode').value = type.compendiumCode;
  champType('met').value = versChamp(type.met);
  champType('nameFr').value = type.nameFr;
  champType('nameEn').value = type.nameEn;
  champType('difficulty').value = type.difficulty;
  champType('instructionsFr').value = type.instructionsFr || '';
  champType('instructionsEn').value = type.instructionsEn || '';
  // Une catégorie absente du référentiel (cas improbable) reste choisie
  const select = champType('activityCategoryID');
  if (type.activityCategory && !Array.from(select.options).some(option => option.value === type.activityCategoryID)) {
    select.append(el('option', { value: type.activityCategoryID, texte: type.activityCategory.nameFr }));
  }
  select.value = type.activityCategoryID;
  const coches = new Set((type.muscleGroups || []).map(groupe => groupe.id));
  document.querySelectorAll('input[name="muscleGroupIDs"]').forEach(caseACocher => {
    caseACocher.checked = coches.has(caseACocher.value);
  });
  afficherEtatType(type);
}

function afficherEtatType(type) {
  const zone = document.getElementById('etat-type');
  const elements = [type.isArchived ? badgeStatut('Archivé', 'neutre') : badgeStatut('Actif', 'succes')];
  if (type.isArchived) {
    elements.push(el('button', { type: 'button', className: 'btn btn-secondaire btn-petit', onclick: desarchiverTypeCourant, texte: 'Désarchiver' }));
  }
  zone.replaceChildren(...elements);
  zone.hidden = false;
}

function lireValeursType() {
  return {
    compendiumCode: champType('compendiumCode').value,
    metTexte: champType('met').value,
    met: lireNombre(champType('met').value),
    nameFr: champType('nameFr').value,
    nameEn: champType('nameEn').value,
    activityCategoryID: champType('activityCategoryID').value,
    difficulty: champType('difficulty').value,
    instructionsFr: champType('instructionsFr').value,
    instructionsEn: champType('instructionsEn').value,
    muscleGroupIDs: Array.from(document.querySelectorAll('input[name="muscleGroupIDs"]:checked')).map(caseACocher => caseACocher.value)
  };
}

// POST /backoffice/activity-types ou PATCH /backoffice/activity-types/{activityTypeID}
async function enregistrerType(evenement) {
  evenement.preventDefault();
  effacerMessages();
  const formulaire = document.getElementById('formulaire-type');
  const valeurs = lireValeursType();
  const erreurs = validerTypeActivite(valeurs, !idType);
  afficherErreursChamps(formulaire, erreurs);
  if (erreurs.length > 0) return;

  const bouton = document.getElementById('bouton-enregistrer');
  bouton.disabled = true;
  try {
    if (idType) {
      typeCourant = await appelApi(`/backoffice/activity-types/${segment(idType)}`, { methode: 'PATCH', corps: corpsModificationType(valeurs) });
      remplirFormulaireType(typeCourant);
      montrerSucces(`« ${typeCourant.nameFr} » est modifié.`);
    } else {
      const cree = await appelApi('/backoffice/activity-types', { methode: 'POST', corps: corpsCreationType(valeurs) });
      retenirSucces(`« ${cree.nameFr} » est ajouté (difficulté : ${libelle(LIBELLES_DIFFICULTE, cree.difficulty).toLowerCase()}).`);
      window.location.href = 'TypesActivite.html';
    }
  } catch (erreur) {
    montrerErreur(erreur.message);
  } finally {
    bouton.disabled = false;
  }
}

// PATCH /backoffice/activity-types/{activityTypeID} { isArchived: false }
async function desarchiverTypeCourant() {
  effacerMessages();
  try {
    typeCourant = await appelApi(`/backoffice/activity-types/${segment(idType)}`, { methode: 'PATCH', corps: { isArchived: false } });
    afficherEtatType(typeCourant);
    montrerSucces(`« ${typeCourant.nameFr} » est désarchivé : il est de nouveau proposé.`);
  } catch (erreur) {
    montrerErreur(erreur.message);
  }
}
