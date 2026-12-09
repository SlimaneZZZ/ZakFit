// Boîtes de dialogue de la maquette (remplacent confirm() et alert()).
// Focus gardé dans la boîte, Échap pour annuler, focus rendu au bouton d'origine à la fermeture.

let compteurDialogues = 0;

// Ouvre une boîte construite par « contenu(fermer) » ; renvoie une promesse résolue par fermer(valeur)
function ouvrirDialogue({ titre, icone: nomIcone = null, ton = 'neutre', contenu }) {
  return new Promise(resolve => {
    compteurDialogues += 1;
    const idTitre = `dialogue-titre-${compteurDialogues}`;
    const origine = document.activeElement;
    const fond = el('div', { className: 'modal-fond' });
    const boite = el('div', { className: 'modal', role: 'dialog', 'aria-modal': 'true', 'aria-labelledby': idTitre });

    function fermer(valeur) {
      document.removeEventListener('keydown', clavier);
      fond.remove();
      if (origine && typeof origine.focus === 'function' && document.contains(origine)) origine.focus();
      resolve(valeur);
    }

    // Échap annule ; Tab reste dans la boîte
    function clavier(evenement) {
      if (evenement.key === 'Escape') {
        evenement.preventDefault();
        fermer(null);
        return;
      }
      if (evenement.key !== 'Tab') return;
      const focusables = Array.from(boite.querySelectorAll('button, input, select, textarea, [href]')).filter(e => !e.disabled);
      if (focusables.length === 0) return;
      const premier = focusables[0];
      const dernier = focusables[focusables.length - 1];
      if (evenement.shiftKey && document.activeElement === premier) {
        evenement.preventDefault();
        dernier.focus();
      } else if (!evenement.shiftKey && document.activeElement === dernier) {
        evenement.preventDefault();
        premier.focus();
      }
    }

    if (nomIcone) boite.append(el('div', { className: `modal-icone modal-icone-${ton}` }, icone(nomIcone, 20)));
    boite.append(el('h2', { className: 'modal-titre', id: idTitre, texte: titre }));
    boite.append(contenu(fermer));
    fond.append(boite);
    fond.addEventListener('mousedown', evenement => {
      if (evenement.target === fond) fermer(null);
    });
    document.addEventListener('keydown', clavier);
    document.body.append(fond);

    const cible = boite.querySelector('[data-focus-initial]') || boite.querySelector('button');
    if (cible) cible.focus();
  });
}

// Confirmation : true si l'action est confirmée, false sinon
async function confirmer({ titre, texte, note = null, boutonConfirmer = 'Confirmer', danger = false }) {
  const reponse = await ouvrirDialogue({
    titre,
    icone: danger ? 'poubelle' : 'info',
    ton: danger ? 'danger' : 'neutre',
    contenu: fermer => el('div', {}, [
      el('p', { className: 'modal-texte', texte }),
      note ? el('p', { className: 'modal-note', texte: note }) : null,
      el('div', { className: 'modal-actions' }, [
        el('button', { type: 'button', className: 'btn btn-secondaire', 'data-focus-initial': true, onclick: () => fermer(false), texte: 'Annuler' }),
        el('button', { type: 'button', className: danger ? 'btn btn-danger' : 'btn btn-principal', onclick: () => fermer(true), texte: boutonConfirmer })
      ])
    ])
  });
  return reponse === true;
}

// Message d'erreur dans une boîte (refus de l'API pendant une action)
async function afficherAlerte(texte, titre = 'Action impossible') {
  await ouvrirDialogue({
    titre,
    icone: 'alerte',
    ton: 'danger',
    contenu: fermer => el('div', {}, [
      el('p', { className: 'modal-texte', role: 'alert', texte }),
      el('div', { className: 'modal-actions' }, [
        el('button', { type: 'button', className: 'btn btn-principal', onclick: () => fermer(true), texte: 'Fermer' })
      ])
    ])
  });
}

// Blocage d'un compte : date de fin facultative (RG06). Renvoie { finBlocage } (chaîne vide sans fin) ou null.
function demanderBlocage(nomCompte) {
  return ouvrirDialogue({
    titre: `Bloquer le compte de ${nomCompte} ?`,
    icone: 'cadenas',
    ton: 'avertissement',
    contenu: fermer => {
      const champ = el('input', { type: 'datetime-local', id: 'fin-blocage', name: 'blockedUntil', 'aria-describedby': 'fin-blocage-aide fin-blocage-erreur', 'data-focus-initial': true });
      const erreur = el('p', { className: 'champ-message', id: 'fin-blocage-erreur', role: 'alert' });
      const formulaire = el('form', { className: 'modal-formulaire', novalidate: true }, [
        el('p', { className: 'modal-texte', texte: "L'accès est coupé dès sa prochaine requête. Ses données sont conservées." }),
        el('div', { className: 'champ' }, [
          el('label', { for: 'fin-blocage', texte: "Bloqué jusqu'au (facultatif)" }),
          champ,
          el('p', { className: 'champ-aide', id: 'fin-blocage-aide', texte: "Date et heure de votre navigateur. Sans date, le blocage dure jusqu'à la réactivation." }),
          erreur
        ]),
        el('div', { className: 'modal-actions' }, [
          el('button', { type: 'button', className: 'btn btn-secondaire', onclick: () => fermer(null), texte: 'Annuler' }),
          el('button', { type: 'submit', className: 'btn btn-principal', texte: 'Bloquer' })
        ])
      ]);
      formulaire.addEventListener('submit', evenement => {
        evenement.preventDefault();
        const erreurs = validerFinBlocage(champ.value);
        if (erreurs.length > 0) {
          erreur.textContent = erreurs[0].message;
          champ.setAttribute('aria-invalid', 'true');
          champ.focus();
          return;
        }
        fermer({ finBlocage: champ.value });
      });
      return formulaire;
    }
  });
}
