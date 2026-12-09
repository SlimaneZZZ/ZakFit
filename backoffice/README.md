# Back-office ZakFit

Back-office web des administrateurs : HTML, CSS et JavaScript natifs, sans framework, sans dépendance, sans étape de build. Une page HTML par écran, appels à l'API par `fetch`.

## Lancer

1. Lancer l'API (voir `backend/`), qui écoute sur `http://127.0.0.1:8090`.
2. Servir ce dossier sur le port 5500, depuis la racine du dépôt :

   ```sh
   python3 -m http.server 5500 --bind 127.0.0.1 --directory backoffice
   ```

3. Ouvrir **http://127.0.0.1:5500** (et non `localhost` : l'origine autorisée par le CORS de l'API doit correspondre exactement à l'adresse ouverte).
4. Se connecter avec un compte administrateur. Un compte non administrateur est refusé.

L'adresse de l'API se change à un seul endroit : `js/config.js`.

## Structure

```
backoffice/
├── index.html              redirige vers la connexion
├── assets/logo.png
├── css/                    base.css (jetons de la maquette, composants) + une feuille par écran
├── pages/                  Connexion, TableauDeBord, Utilisateurs, Aliments, FormulaireAliment,
│                           TypesActivite, FormulaireTypeActivite, Journal
├── js/
│   ├── config.js           adresse de l'API
│   ├── utils/              fonctions pures, testées : erreurs, format, requetes, validation, stats
│   ├── services/           session.js (jeton en sessionStorage), api.js (fetch + erreurs)
│   ├── components/         dom, icones, modal, menu, pagination, sidebar
│   └── controllers/        un contrôleur par page
└── tests/                  tests node des modules sans DOM
```

Ordre de chargement dans chaque page : `config.js` et `session.js` dans le `<head>` (une page protégée reste masquée tant que la session n'est pas vérifiée), puis en fin de `<body>` les utils, `api.js`, les composants et le contrôleur de la page.

## Règles

- Jeton seulement en `sessionStorage` et dans l'en-tête `Authorization`, effacé à la déconnexion et à la fermeture de l'onglet.
- Tout texte venu de l'API passe par `textContent` ou des nœuds texte, jamais `innerHTML`.
- Un 401, ou un 403 avec un code de compte (`account_blocked`, `account_suspended`, `admin_only`), renvoie à la connexion avec le message de l'API.
- Les contrôles des formulaires reprennent ceux de l'API (RG18 à RG21, RG29) ; l'API reste juge.

## Tests

```sh
node --test backoffice/tests/*.test.js
```
