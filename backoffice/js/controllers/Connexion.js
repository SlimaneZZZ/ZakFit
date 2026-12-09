// Connexion au back-office (UC30, US30). POST /auth/login avec le fuseau du navigateur (RG23).
// Un compte qui n'est pas administrateur est refusé, et son jeton n'est jamais gardé (RG44).

const MESSAGE_REFUS = "Ce compte n'a pas accès au back-office.";

// Déjà connecté dans cet onglet : direction le tableau de bord
if (sessionValide()) {
  window.location.replace('TableauDeBord.html');
}

document.addEventListener('DOMContentLoaded', () => {
  const message = lireMessageConnexion();
  if (message) afficherErreurConnexion(message);
  document.getElementById('formulaire-connexion').addEventListener('submit', seConnecter);
});

async function seConnecter(evenement) {
  evenement.preventDefault();
  const champEmail = document.getElementById('email');
  const champMotDePasse = document.getElementById('mot-de-passe');
  const bouton = document.getElementById('bouton-connexion');
  const email = champEmail.value.trim();

  if (email === '' || champMotDePasse.value === '') {
    afficherErreurConnexion("Saisissez l'adresse e-mail et le mot de passe.");
    (email === '' ? champEmail : champMotDePasse).focus();
    return;
  }

  bouton.disabled = true;
  bouton.textContent = 'Connexion…';
  try {
    const reponse = await appelApi('/auth/login', {
      methode: 'POST',
      publique: true,
      corps: {
        email,
        password: champMotDePasse.value,
        timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone
      }
    });

    // Le rôle vient du compte renvoyé par l'API : sans rôle admin, rien n'est gardé
    if (!reponse || !reponse.user || reponse.user.role !== 'admin') {
      fermerSession();
      champMotDePasse.value = '';
      afficherErreurConnexion(MESSAGE_REFUS);
      return;
    }
    ouvrirSession(reponse);
    window.location.replace('TableauDeBord.html');
  } catch (erreur) {
    champMotDePasse.value = '';
    afficherErreurConnexion(erreur.message);
  } finally {
    bouton.disabled = false;
    bouton.textContent = 'Se connecter';
  }
}

// Bandeau rouge de la maquette « Log in refused », annoncé aux lecteurs d'écran (role="alert")
function afficherErreurConnexion(texte) {
  const zone = document.getElementById('message-erreur');
  zone.replaceChildren(icone('alerte', 16), document.createTextNode(texte));
  zone.hidden = false;
}

