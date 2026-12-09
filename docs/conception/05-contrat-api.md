# ZakFit — contrat d'API

Version 1 du 27/11/2026. Le contrat complet, qui fait foi, est le fichier OpenAPI 3.1 [`api/openapi.yaml`](api/openapi.yaml) : 51 chemins, 78 opérations, 126 schémas, des exemples sur les opérations principales. Vapor le sert sous forme de page Swagger. Ce document en est la synthèse, pour la relecture.

Sources : [`01-analyse-fonctionnelle.md`](01-analyse-fonctionnelle.md) (UC, US, RG01 à RG53), [`02-formules.md`](02-formules.md), [`03-dictionnaire.md`](03-dictionnaire.md), [`04-mcd-mld-mpd.md`](04-mcd-mld-mpd.md) et [`sql/01-schema.sql`](sql/01-schema.sql). Les conventions de code et de nommage reprennent celles du projet LineUp (contrôleurs `appios` et `backoffice`, DTO, enum d'erreurs `AbortError`).

## 1. Conventions

### Préfixes, rôles et sécurité

| Préfixe | Accès | Contrôle |
|---|---|---|
| `/auth` | Public | `register` et `login` seulement |
| `/appios` | Tout compte connecté | `JWTMiddleware` (jeton valide), puis `AccountStatusMiddleware` (compte relu en base, statut contrôlé, compte rangé dans la requête) |
| `/backoffice` | Rôle `admin` | Les deux mêmes, puis `AdminMiddleware`, qui lit le rôle du compte relu en base, jamais celui du jeton (RG44) |

- **Jeton** : JWT signé, envoyé dans `Authorization: Bearer <jeton>`. Il ne contient que l'identifiant de l'utilisateur (`sub`), sa date d'émission (`iat`) et son expiration (`exp`), 7 jours après la connexion (RG05). Contrairement au `StaffMiddleware` de LineUp, aucun contrôle ne lit le rôle dans le jeton : il vient du compte relu en base. La réponse de connexion donne `token` et `expiresAt`.
- **À chaque requête protégée**, l'API relit le compte : un compte bloqué ou suspendu reçoit 403, même avec un jeton valide, et un blocage dont la date de fin est passée est levé à cette requête (RG06). Un rôle retiré prend effet à la requête suivante.
- **Pas de déconnexion côté serveur** : l'app efface le jeton du Trousseau (RG08).
- **Changement de mot de passe** (depuis le 09/12) : il révoque les jetons émis avant lui. Le compte relu porte `password_changed_at`, et un jeton émis avant cette seconde reçoit 401, comme un jeton expiré. `PATCH /appios/profile/password` renvoie un nouveau jeton, avec la même réponse que la connexion (200, `token`, `expiresAt`, `user`) : l'appareil qui change le mot de passe reste connecté, les autres reviennent à la connexion. Un jeton sans `iat`, émis avant le 09/12, reçoit 401 : une seule reconnexion (RG08).
- **Données de l'utilisateur** : l'identifiant vient toujours du jeton, jamais de l'URL. La ressource d'un autre utilisateur répond 404, comme si elle n'existait pas (RG09).
- **Consentement santé** : les routes qui lisent ou écrivent une donnée de santé (profil de santé, pesées, imports de Santé, objectif calculé) répondent 409 sans consentement actif (RG10).
- **Back-office** : il appelle aussi les référentiels de `/appios` (allergènes, groupes, catégories, groupes musculaires), puisqu'un administrateur est un compte connecté. Aucune route du back-office ne renvoie de donnée de santé individuelle (RG45).

### Nommage

- **Chemins** : anglais, kebab-case, ressources au pluriel (`/appios/favorite-meals`, `/backoffice/activity-types`). Exceptions assumées : les ressources uniques de l'utilisateur connecté restent au singulier (`profile`, `health-profile`, `calorie-goal`, `dashboard`, `history`, `export`). Une action qui n'est ni un ajout ni une suppression est un sous-chemin en `PATCH`, comme `cancel` dans LineUp : `/appios/health-consents/withdraw`, `/backoffice/users/{userID}/status`.
- **Paramètres de chemin** : `{mealID}`, `{foodID}`… comme `:reservationID` dans LineUp.
- **Champs JSON** : camelCase anglais tiré du nom de la colonne. `kcal_100g` donne `kcal100g`, `protein_g_target` donne `proteinGTarget`, `eaten_on` donne `eatenOn`. L'identifiant propre d'une ressource s'appelle `id`. Une clé étrangère prend le suffixe `ID`, comme `categoryID` dans LineUp : `id_food` donne `foodID`, `health_uuid` donne `healthUUID`. Les valeurs calculées, qui n'ont pas de colonne, ont un nom descriptif (`totals`, `effectiveKcal`, `burned`).
- **Listes de valeurs** : les valeurs des `ENUM` du schéma SQL, telles quelles (`breakfast`, `computed`, `very_active`…).

### Formats

| Donnée | Format | Exemple |
|---|---|---|
| Identifiant | UUID en chaîne | `"1574251b-58e4-5550-8303-43da54e6be07"` |
| Instant (`DATETIME(6)` UTC) | ISO 8601 UTC | `"2026-11-27T11:30:00Z"` |
| Jour local (`DATE`) | `AAAA-MM-JJ`, dans le fuseau du profil | `"2026-11-27"` (repas, pesées, énergie active, validité des objectifs) |
| Heure locale (`TIME`) | `hh:mm` | `"18:00"` (rappels) |
| Grammes et kcal calculés (`DECIMAL`) : lignes de repas, totaux, kcal d'une séance | Nombre JSON, 2 décimales au plus | `290.50` |
| Valeurs d'un aliment pour 100 g | Nombre JSON, à la précision de la colonne (3 décimales pour l'énergie, 4 pour les grammes) | `0.023` |

- Le fuseau (nom IANA) est enregistré dans le profil : l'app l'envoie à la connexion et quand il change (RG23). Il sert aux jours locaux, aux semaines ISO (lundi au dimanche) et aux mois civils (RG38). Le jour local d'un repas (`eatenOn`) et d'une séance (`performedOn`) est figé à l'enregistrement : changer de fuseau ne déplace pas les jours passés (RG38). `performedOn` est calculé par l'API depuis `performedAt` et le fuseau du profil ; il est en lecture seule, le client ne l'envoie pas.
- Les calculs se font en décimal, sans arrondi intermédiaire. L'API renvoie 2 décimales ; l'arrondi d'affichage (kcal à l'unité, macros à 0,1 g, 0,5 vers le haut) est fait par le client (`02-formules.md` §5).
- Les alertes et recommandations du tableau de bord sont des **codes avec des valeurs** (`macro_low`, `missingG: 36.23`) : l'app compose le texte en français ou en anglais (RG49). Seuls les messages d'erreur sont rédigés en français par l'API.
- Le client n'envoie jamais de valeur nutritionnelle pour un repas : seulement l'aliment, la quantité en grammes ou l'unité et le nombre d'unités. L'API calcule et fige les valeurs (RG24, RG25).

### Erreurs

Format de Vapor (`AbortError`), comme l'enum `ReservationsError` de LineUp :

```json
{ "error": true, "reason": "Repas introuvable." }
```

Les 403 d'accès ajoutent un code lisible par la machine (`code` : `account_blocked`, `account_suspended` ou `admin_only`) et, pour un blocage daté, son jour de fin au fuseau du profil (`blockedUntil`). Le client reconnaît le compte bloqué ou suspendu à ce code, jamais au texte ; les autres erreurs n'ont pas ces clés.

```json
{ "error": true, "reason": "Ton compte est bloqué jusqu'au 15/12/2026.", "code": "account_blocked", "blockedUntil": "2026-12-15" }
```

| Code | Quand |
|---|---|
| 400 | Validation : corps ou paramètre mal formé, identifiant qui n'est pas un UUID, valeur hors bornes, règle de gestion non respectée, plage dont la fin précède le début. Aussi un mot de passe actuel incorrect (changement de mot de passe, suppression du compte) |
| 401 | Jeton absent, invalide, expiré ou émis avant le dernier changement de mot de passe (RG08) ; identifiants de connexion invalides, avec un message unique (RG04) |
| 403 | Compte bloqué ou suspendu (RG06), rôle insuffisant (RG44), aliment de base modifié depuis l'app |
| 404 | Ressource absente, ou appartenant à un autre utilisateur (RG09). Aussi un identifiant du corps qui ne désigne rien (aliment, unité, type, catégorie, allergène), comme `noWorkshop` dans LineUp |
| 409 | Conflit d'état ou d'unicité : email ou nom de favori déjà pris, consentement absent ou déjà actif, objectif d'activité déjà en cours, pesée du jour existante, élément archivé, unité utilisée, code du Compendium existant, action d'un administrateur sur son propre compte ou sur un compte administrateur |

### Pagination

Format de Vapor (`.paginate(for: req)`), comme l'index du back-office de LineUp :

```json
{ "items": [ ... ], "metadata": { "page": 1, "per": 10, "total": 42 } }
```

Paramètres `page` (1 par défaut) et `per` (10 par défaut, 100 au plus). Une valeur hors bornes répond 400 ; elle n'est pas ramenée dans les bornes. Les listes paginées : recherche d'aliments, activités, utilisateurs, aliments de base, types d'activité, journal d'administration. Les autres listes sont bornées par une plage de dates (366 jours au plus) ou par nature (référentiels, favoris, réglages).

### Suppression et archivage

`DELETE` sur un aliment ou un type d'activité supprime l'élément s'il n'a jamais été utilisé, et l'archive sinon (RG22, RG46). La réponse 200 dit ce qui a été fait : `{ "id": "…", "outcome": "deleted" }` ou `"archived"`. Une séance ou une pesée importée de Santé n'est pas supprimée mais marquée ignorée (`is_ignored`) : elle n'est plus renvoyée, n'entre plus dans les calculs et ne revient pas au prochain import (RG33, RG39). Une séance ou une pesée saisie est supprimée. Un objectif d'activité est clos, pas effacé (RG37), sauf s'il a commencé le jour même : sa ligne est alors supprimée, car la clore donnerait `valid_to` avant `valid_from`.

## 2. Tableau des routes

Rôle « Utilisateur » : tout compte connecté, sous `/appios`. Les erreurs 401 et 403 valent pour toutes les routes protégées.

### Authentification

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| POST | `/auth/register` | Public | Créer un compte utilisateur | UC01 | RG01, RG02, RG03, RG07, RG12, RG23, RG42 | 201 | 400, 409 |
| POST | `/auth/login` | Public | Se connecter (app iOS et back-office) | UC02, UC30 | RG04, RG05, RG06, RG08, RG23, RG44, RG53 | 200 | 400, 401, 403 |

### Profil

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/profile` | Utilisateur | Lire son profil | UC03, UC05 | RG03, RG09 | 200 | 401, 403 |
| PATCH | `/appios/profile` | Utilisateur | Modifier son nom, son prénom ou son email | UC05 | RG01 | 200 | 400, 401, 403, 409 |
| DELETE | `/appios/profile` | Utilisateur | Supprimer son compte | UC07 | RG07, RG43, RG48 | 204 | 400, 401, 403, 409 |
| PATCH | `/appios/profile/password` | Utilisateur | Changer de mot de passe (renvoie un nouveau jeton) | UC05 | RG02, RG03, RG08 | 200 | 400, 401, 403 |
| PATCH | `/appios/profile/time-zone` | Utilisateur | Enregistrer le fuseau horaire de l'appareil | UC05 | RG23, RG38 | 200 | 400, 401, 403 |

### Consentement santé

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/health-consents` | Utilisateur | Lire l'historique de ses consentements | UC04, UC28 | RG10, RG11 | 200 | 401, 403 |
| POST | `/appios/health-consents` | Utilisateur | Donner son consentement santé | UC04 | RG10 | 201 | 400, 401, 403, 409 |
| PATCH | `/appios/health-consents/withdraw` | Utilisateur | Retirer son consentement santé | UC28 | RG11, RG52 | 200 | 401, 403, 409 |

### Profil de santé

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/health-profile` | Utilisateur | Lire son profil de santé | UC05 | RG10, RG34, RG39 | 200 | 401, 403, 409 |
| PATCH | `/appios/health-profile` | Utilisateur | Mettre à jour son profil de santé, ses régimes et ses allergènes | UC03, UC05 | RG12, RG13, RG16, RG17, RG34, RG52 | 200 | 400, 401, 403, 404, 409 |

### Référentiels

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/allergens` | Utilisateur | Lister les 14 allergènes réglementaires | UC05, UC12 | RG17, RG21, RG49 | 200 | 401, 403 |
| GET | `/appios/food-groups` | Utilisateur | Lister les groupes d'aliments de CIQUAL | UC12, UC13, UC34 | RG19, RG49 | 200 | 401, 403 |
| GET | `/appios/activity-categories` | Utilisateur | Lister les catégories d'activité avec leurs types | UC08 | RG29 | 200 | 401, 403 |
| GET | `/appios/activity-types` | Utilisateur | Lister les types d'activité | UC08, UC10 | RG29 | 200 | 400, 401, 403 |
| GET | `/appios/muscle-groups` | Utilisateur | Lister les groupes musculaires | UC08, UC35 | RG29 | 200 | 401, 403 |

### Aliments

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/foods` | Utilisateur | Rechercher un aliment | UC12 | RG19, RG21, RG22, RG46, RG51 | 200 | 400, 401, 403 |
| POST | `/appios/foods` | Utilisateur | Créer un aliment personnalisé | UC13 | RG18, RG19, RG20, RG21, RG49 | 201 | 400, 401, 403, 404 |
| GET | `/appios/foods/{foodID}` | Utilisateur | Lire le détail d'un aliment | UC12, UC14 | RG09, RG19, RG20, RG21, RG22 | 200 | 400, 401, 403, 404 |
| PATCH | `/appios/foods/{foodID}` | Utilisateur | Modifier un aliment personnalisé | UC13 | RG18, RG19, RG21, RG25 | 200 | 400, 401, 403, 404, 409 |
| DELETE | `/appios/foods/{foodID}` | Utilisateur | Supprimer ou archiver un aliment personnalisé | UC13 | RG22 | 200 | 400, 401, 403, 404 |
| POST | `/appios/foods/{foodID}/portions` | Utilisateur | Ajouter une unité à un aliment personnalisé | UC13 | RG20, RG49 | 201 | 400, 401, 403, 404, 409 |
| DELETE | `/appios/foods/{foodID}/portions/{foodPortionID}` | Utilisateur | Supprimer une unité d'un aliment personnalisé | UC13 | RG20 | 204 | 400, 401, 403, 404, 409 |

### Repas

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/meals` | Utilisateur | Lister ses repas d'un jour ou d'une plage | UC18 | RG23, RG26 | 200 | 400, 401, 403 |
| POST | `/appios/meals` | Utilisateur | Ajouter un repas, à la main, depuis un favori ou depuis une photo | UC14, UC15, UC16 | RG19, RG20, RG23, RG24, RG25, RG27, RG28 | 201 | 400, 401, 403, 404, 409 |
| GET | `/appios/meals/{mealID}` | Utilisateur | Lire un repas | UC18, UC19 | RG09, RG26 | 200 | 400, 401, 403, 404 |
| PUT | `/appios/meals/{mealID}` | Utilisateur | Modifier un repas | UC19 | RG22, RG23, RG24, RG25, RG26 | 200 | 400, 401, 403, 404, 409 |
| DELETE | `/appios/meals/{mealID}` | Utilisateur | Supprimer un repas | UC19 | RG09 | 204 | 400, 401, 403, 404 |

### Favoris

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/favorite-meals` | Utilisateur | Lister ses repas favoris | UC15, UC17 | RG27 | 200 | 401, 403 |
| POST | `/appios/favorite-meals` | Utilisateur | Enregistrer un repas favori | UC17 | RG20, RG27 | 201 | 400, 401, 403, 404, 409 |
| GET | `/appios/favorite-meals/{favoriteMealID}` | Utilisateur | Lire un favori pour préremplir un repas | UC15 | RG27 | 200 | 400, 401, 403, 404 |
| PATCH | `/appios/favorite-meals/{favoriteMealID}` | Utilisateur | Renommer un favori ou remplacer ses lignes | UC17 | RG27 | 200 | 400, 401, 403, 404, 409 |
| DELETE | `/appios/favorite-meals/{favoriteMealID}` | Utilisateur | Supprimer un favori | UC17 | RG09, RG27 | 204 | 400, 401, 403, 404 |

### Activités

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/activities` | Utilisateur | Lister, filtrer et trier ses séances | UC10 | RG31, RG32, RG33, RG38 | 200 | 400, 401, 403 |
| POST | `/appios/activities` | Utilisateur | Ajouter une séance | UC08, UC09 | RG29, RG30, RG31, RG33, RG38 | 201 | 400, 401, 403, 404, 409 |
| POST | `/appios/activities/estimate` | Utilisateur | Estimer les calories d'une séance avant de l'enregistrer | UC09 | RG10, RG12, RG31 | 200 | 400, 401, 403, 404 |
| POST | `/appios/activities/import` | Utilisateur | Importer un lot de séances depuis Santé | UC26 | RG10, RG30, RG31, RG33, RG38, RG40 | 200 | 400, 401, 403, 409 |
| GET | `/appios/activities/{activityID}` | Utilisateur | Lire une séance | UC10, UC11 | RG09 | 200 | 400, 401, 403, 404 |
| PATCH | `/appios/activities/{activityID}` | Utilisateur | Modifier une séance | UC11 | RG29, RG30, RG31, RG33, RG38 | 200 | 400, 401, 403, 404, 409 |
| DELETE | `/appios/activities/{activityID}` | Utilisateur | Supprimer une séance | UC11 | RG33 | 204 | 400, 401, 403, 404 |

### Pesées

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/weigh-ins` | Utilisateur | Lister ses pesées pour la courbe | UC22, UC29 | RG39 | 200 | 400, 401, 403, 409 |
| POST | `/appios/weigh-ins` | Utilisateur | Enregistrer une pesée | UC22 | RG10, RG13, RG33, RG34, RG39, RG52 | 200, 201 | 400, 401, 403, 409 |
| POST | `/appios/weigh-ins/import` | Utilisateur | Importer un lot de pesées depuis Santé | UC26 | RG10, RG13, RG33, RG34, RG39, RG52 | 200 | 400, 401, 403, 409 |
| DELETE | `/appios/weigh-ins/{weighInID}` | Utilisateur | Supprimer une pesée | UC22 | RG09, RG33, RG34, RG39, RG52 | 204 | 400, 401, 403, 404 |

### Énergie active

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/active-energy-days` | Utilisateur | Lire l'énergie active importée de Santé | UC26 | RG40 | 200 | 400, 401, 403, 409 |
| POST | `/appios/active-energy-days/import` | Utilisateur | Importer un lot d'énergie active depuis Santé | UC26 | RG10, RG33, RG40 | 200 | 400, 401, 403, 409 |

### Objectifs

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/calorie-goal` | Utilisateur | Lire son objectif calorique, avec la cible effective | UC20 | RG12, RG34, RG35, RG36 | 200 | 401, 403, 404 |
| PUT | `/appios/calorie-goal` | Utilisateur | Définir ou modifier le mode, la valeur saisie et les macros | UC20 | RG34, RG35, RG36, RG52 | 200 | 400, 401, 403, 409 |
| GET | `/appios/calorie-goal/history` | Utilisateur | Lire l'historique des versions de l'objectif calorique | UC20, UC24 | RG11, RG52 | 200 | 400, 401, 403 |
| GET | `/appios/activity-goals` | Utilisateur | Lister ses objectifs d'activité | UC21 | RG37 | 200 | 401, 403 |
| POST | `/appios/activity-goals` | Utilisateur | Créer un objectif d'activité | UC21 | RG37 | 201 | 400, 401, 403, 404, 409 |
| PATCH | `/appios/activity-goals/{activityGoalID}` | Utilisateur | Modifier la valeur d'un objectif d'activité (nouvelle version) | UC21 | RG37 | 200 | 400, 401, 403, 404, 409 |
| DELETE | `/appios/activity-goals/{activityGoalID}` | Utilisateur | Supprimer un objectif d'activité | UC21 | RG37 | 204 | 400, 401, 403, 404, 409 |

### Tableau de bord

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/dashboard` | Utilisateur | Lire le tableau de bord d'un jour | UC23 | RG26, RG31, RG37, RG38, RG40, RG41, RG49, RG52 | 200 | 400, 401, 403 |

### Historique

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/history` | Utilisateur | Lire les résumés par jour, par semaine ou par mois | UC24 | RG26, RG31, RG38, RG40, RG52 | 200 | 400, 401, 403 |
| GET | `/appios/history/days/{date}` | Utilisateur | Lire le détail d'un jour | UC24 | RG26, RG40, RG52 | 200 | 400, 401, 403 |

### Rappels

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/reminder-settings` | Utilisateur | Lire ses réglages de rappels et de messages | UC25 | RG42 | 200 | 401, 403 |
| PATCH | `/appios/reminder-settings/{kind}` | Utilisateur | Modifier un réglage de rappel | UC25 | RG42 | 200 | 400, 401, 403 |

### Export

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/appios/export` | Utilisateur | Exporter une période en CSV (bonus) | UC27 | RG31, RG33, RG38 | 200 | 400, 401, 403 |

### Back-office utilisateurs

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/backoffice/users` | Admin | Lister, rechercher et filtrer les utilisateurs | UC31 | RG44, RG45, RG53 | 200 | 400, 401, 403 |
| GET | `/backoffice/users/{userID}` | Admin | Lire la fiche d'un utilisateur | UC31 | RG45 | 200 | 400, 401, 403, 404 |
| DELETE | `/backoffice/users/{userID}` | Admin | Supprimer un utilisateur | UC33 | RG07, RG43, RG48 | 204 | 400, 401, 403, 404, 409 |
| PATCH | `/backoffice/users/{userID}/status` | Admin | Bloquer, suspendre ou réactiver un utilisateur | UC32 | RG06, RG07, RG48 | 200 | 400, 401, 403, 404, 409 |

### Back-office aliments

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/backoffice/foods` | Admin | Lister les aliments de base | UC34 | RG19, RG46 | 200 | 400, 401, 403 |
| POST | `/backoffice/foods` | Admin | Ajouter un aliment de base | UC34 | RG18, RG19, RG20, RG21, RG46, RG48, RG49 | 201 | 400, 401, 403, 404 |
| GET | `/backoffice/foods/{foodID}` | Admin | Lire un aliment de base | UC34 | RG19 | 200 | 400, 401, 403, 404 |
| PATCH | `/backoffice/foods/{foodID}` | Admin | Modifier ou désarchiver un aliment de base | UC34 | RG18, RG21, RG25, RG46, RG48 | 200 | 400, 401, 403, 404 |
| DELETE | `/backoffice/foods/{foodID}` | Admin | Supprimer ou archiver un aliment de base | UC34 | RG46, RG48 | 200 | 400, 401, 403, 404 |
| POST | `/backoffice/foods/{foodID}/portions` | Admin | Ajouter une unité à un aliment de base | UC34 | RG20, RG48, RG49 | 201 | 400, 401, 403, 404, 409 |
| DELETE | `/backoffice/foods/{foodID}/portions/{foodPortionID}` | Admin | Supprimer une unité d'un aliment de base | UC34 | RG20, RG48 | 204 | 400, 401, 403, 404, 409 |

### Back-office types d'activité

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/backoffice/activity-types` | Admin | Lister les types d'activité | UC35 | RG29, RG46 | 200 | 400, 401, 403 |
| POST | `/backoffice/activity-types` | Admin | Créer un type d'activité du Compendium | UC35 | RG29, RG48 | 201 | 400, 401, 403, 404, 409 |
| GET | `/backoffice/activity-types/{activityTypeID}` | Admin | Lire un type d'activité | UC35 | RG29 | 200 | 400, 401, 403, 404 |
| PATCH | `/backoffice/activity-types/{activityTypeID}` | Admin | Modifier ou désarchiver un type d'activité | UC35 | RG29, RG46, RG48 | 200 | 400, 401, 403, 404 |
| DELETE | `/backoffice/activity-types/{activityTypeID}` | Admin | Supprimer ou archiver un type d'activité | UC35 | RG46, RG48 | 200 | 400, 401, 403, 404 |

### Back-office statistiques

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/backoffice/stats` | Admin | Lire le tableau de bord global | UC36 | RG38, RG45, RG47, RG52, RG53 | 200 | 400, 401, 403 |

### Back-office journal

| Méthode | Chemin | Rôle | Objet | UC | RG | Succès | Erreurs |
|---|---|---|---|---|---|---|---|
| GET | `/backoffice/admin-actions` | Admin | Lire le journal des actions d'administration | UC32, UC33, UC34, UC35 | RG48 | 200 | 400, 401, 403 |

## 3. Correspondance entre routes et tables

Les 26 tables du MLD sont toutes servies par au moins une route.

| Routes | Tables lues | Tables écrites |
|---|---|---|
| `POST /auth/register` | `user` (unicité de l'email) | `user`, `reminder_setting` (4 réglages par défaut) |
| `POST /auth/login` | `user` | `user` (fuseau, blocage levé), `login_event` |
| `/appios/profile`, `password`, `time-zone` | `user`, `health_consent`, `calorie_goal` | `user` |
| `DELETE /appios/profile` | `user`, `admin_action` | `meal` puis `favorite_meal`, puis `user`, dont la cascade efface `meal_item`, `favorite_item`, `food`, `food_portion`, `food_allergen`, `activity`, `weigh_in`, `daily_active_energy`, `health_profile`, `health_profile_allergen`, `health_consent`, `calorie_goal`, `calorie_target_history`, `activity_goal`, `reminder_setting`, `login_event` (RG43, `04-mcd-mld-mpd.md` §4) |
| `/appios/health-consents` | `health_consent` | `health_consent`, `health_profile` (créé vide au consentement) |
| `PATCH /appios/health-consents/withdraw` | `health_consent`, `calorie_goal`, `calorie_target_history` | `health_consent`, `health_profile` et `health_profile_allergen` (effacés), `weigh_in`, `activity` (séances importées effacées, kcal estimées vidées), `daily_active_energy`, `calorie_goal`, `calorie_target_history` (RG11) |
| `/appios/health-profile` | `health_profile`, `health_profile_allergen`, `allergen`, `weigh_in` | `health_profile`, `health_profile_allergen`, `calorie_goal`, `calorie_target_history` |
| Référentiels `/appios/allergens`, `food-groups`, `activity-categories`, `activity-types`, `muscle-groups` | `allergen`, `food_group`, `activity_category`, `activity_type`, `activity_type_muscle_group`, `muscle_group` | — |
| `/appios/foods…` | `food`, `food_group`, `food_allergen`, `food_portion`, `allergen`, `health_profile`, `health_profile_allergen` (compatibilité), `meal_item`, `favorite_item` (utilisation) | `food`, `food_allergen`, `food_portion` |
| `/appios/meals…` | `meal`, `meal_item`, `food`, `food_portion` | `meal`, `meal_item` |
| `/appios/favorite-meals…` | `favorite_meal`, `favorite_item`, `food`, `food_portion` | `favorite_meal`, `favorite_item` |
| `/appios/activities…` | `activity`, `activity_type`, `activity_category`, `weigh_in`, `health_consent`, `health_profile` (âge), `user` (fuseau pour `performed_on`) | `activity` (avec `performed_on` calculé, ou `is_ignored` pour une séance importée supprimée) |
| `/appios/weigh-ins…` | `weigh_in` (hors pesées ignorées), `health_consent` | `weigh_in` (suppression, ou `is_ignored` pour une pesée importée), `calorie_goal` (macros non personnalisées), `calorie_target_history` |
| `/appios/active-energy-days…` | `daily_active_energy`, `health_consent` | `daily_active_energy` |
| `/appios/calorie-goal…` | `calorie_goal`, `calorie_target_history`, `health_profile`, `weigh_in`, `health_consent` | `calorie_goal`, `calorie_target_history` |
| `/appios/activity-goals…` | `activity_goal`, `activity_category` | `activity_goal` |
| `GET /appios/dashboard` | `meal`, `meal_item`, `calorie_target_history`, `activity`, `activity_type`, `daily_active_energy`, `activity_goal`, `weigh_in` | — |
| `/appios/history…` | les mêmes, plus `food`, `food_portion` (détail des repas) | — |
| `/appios/reminder-settings…` | `reminder_setting` | `reminder_setting` |
| `GET /appios/export` | `meal`, `meal_item`, `food`, `food_portion`, `activity`, `activity_type`, `activity_category` | — |
| `/backoffice/users…` | `user`, `activity`, `calorie_goal`, `activity_goal`, `activity_category`, `login_event`, `meal`, `favorite_meal`, `food` | `user` (statut), suppression comme RG43, `admin_action` |
| `/backoffice/foods…` | `food`, `food_group`, `food_allergen`, `food_portion`, `meal_item`, `favorite_item` | `food`, `food_allergen`, `food_portion`, `admin_action` |
| `/backoffice/activity-types…` | `activity_type`, `activity_category`, `activity_type_muscle_group`, `muscle_group`, `activity` | `activity_type`, `activity_type_muscle_group`, `admin_action` |
| `GET /backoffice/stats` | `user`, `login_event`, `meal`, `meal_item`, `activity`, `activity_type`, `activity_category`, `calorie_goal`, `calorie_target_history`, `activity_goal`, `health_profile`, `health_consent` | — |
| `GET /backoffice/admin-actions` | `admin_action`, `user` (nom de l'administrateur) | — |

## 4. Requêtes SQL écrites à la main

Le reste passe par Fluent. Ces requêtes sont des agrégats que Fluent exprime mal ; elles sont écrites en SQL brut (`SQLDatabase.raw`) avec des paramètres liés, jamais par concaténation. Les colonnes de tri viennent d'une liste blanche.

**Fuseau horaire** : toutes les dates de regroupement sont des jours locaux déjà stockés : `meal.eaten_on`, `activity.performed_on`, `weigh_in.weighed_on` et `daily_active_energy.day`. L'API calcule `performed_on` en Swift, à l'enregistrement, depuis `performed_at` et `user.time_zone`, comme `eaten_on`. Le SQL groupe et filtre donc sur ces colonnes, sans `CONVERT_TZ` ni tables de fuseaux dans MariaDB (index `activity(id_user, performed_on)`).

### App iOS

| Route | Requête |
|---|---|
| `GET /appios/history` | Somme des lignes de repas par période (jour, semaine ISO avec `eaten_on - INTERVAL WEEKDAY(eaten_on) DAY`, ou mois), jointe à la somme des kcal, séances et minutes des activités non ignorées groupées par `performed_on` sur la même période, et à la cible de chaque jour qui a un repas, prise par sous-requête dans `calorie_target_history` (dernière version dont `effective_from` ≤ jour, RG52, sinon la plus ancienne si le jour n'est pas antérieur à la création du compte) |
| `GET /appios/dashboard` | Progression des objectifs d'activité du jour : pour chaque objectif valable ce jour-là, somme des séances, minutes ou kcal des activités dont `performed_on` tombe dans sa période, pour sa catégorie (toutes si vide), en excluant les séances ignorées et, pour les kcal, les non renseignées (RG40) |
| `GET /appios/dashboard` | Activité la plus pratiquée de l'utilisateur dans la catégorie de l'objectif, pour la suggestion de RG41 : séances non ignorées de types non archivés, `GROUP BY id_activity_type ORDER BY COUNT(*) DESC, MAX(performed_at) DESC LIMIT 1`, et la marche rapide (17200) si le résultat est vide et qu'elle compte pour l'objectif |
| `GET /appios/foods` | Recherche d'aliments compatibles : nom en `LIKE` avec la collation insensible à la casse et aux accents, tri `CASE WHEN nom LIKE 'texte%'`, et exclusion des incompatibles par `NOT EXISTS` sur `food_allergen` joint à `health_profile_allergen`, plus les conditions sur les booléens de régime (`contains_meat`, `contains_animal_product`, `contains_pork`) |
| `GET /appios/export` | `UNION ALL` des lignes de repas (jointes à l'aliment et à l'unité) et des séances (jointes au type et à la catégorie) de la plage, triées par date |

### Back-office

| Route | Requête |
|---|---|
| `GET /backoffice/users` | Liste des comptes jointe au nombre d'activités non ignorées et aux connexions des 30 derniers jours (sous-requêtes groupées par `id_user`), filtre « objectif atteint » sur les objectifs d'activité de la dernière semaine ISO complète du compte (ligne valable le dimanche), tri sur une colonne de la liste blanche, `LIMIT`/`OFFSET`, et `COUNT(*)` pour `metadata.total` |
| `GET /backoffice/stats` | Inscriptions par période : `COUNT(*)` de `user` groupé par jour, semaine ou mois de `created_at` |
| `GET /backoffice/stats` | Connexions par période : `COUNT(*)` et `COUNT(DISTINCT id_user)` de `login_event`, qui donnent la fréquence des connexions et les utilisateurs actifs (RG53) |
| `GET /backoffice/stats` | Repas par type et séances par catégorie sur la plage (`eaten_on` et `performed_on`), avec la somme des minutes, groupés par `meal_type` et par catégorie |
| `GET /backoffice/stats` | Modes de l'objectif calorique : `COUNT(*)` de `calorie_goal` groupé par `mode` |
| `GET /backoffice/stats` | Objectifs d'activité atteints : pour chaque objectif et chaque période close (jour ou semaine) de la plage où il était valable, comparaison de la somme réalisée à `target_value` ; pour une semaine, seule la ligne valable le dimanche compte |
| `GET /backoffice/stats` | Jours dans l'objectif calorique (consommé compris entre 90 et 110 % de la cible du jour, bornes incluses) : somme des kcal par utilisateur et par jour, jointe à la version de `calorie_target_history` qui s'appliquait ce jour-là (RG52) |
| `GET /backoffice/stats` | Répartitions par tranche d'âge (année en cours moins `birth_year`, tranches `18-29`, `30-44` et `45+`), par sexe et par orientation, comptées sur `health_profile` des comptes au consentement actif, avec le masquage des groupes de moins de 5 appliqué ensuite par l'API (RG47) |

## 5. Choix et interprétations

| Sujet | Choix | Raison |
|---|---|---|
| Noms des clés étrangères | `foodID` plutôt que `idFood` | Convention de LineUp (`categoryID`), plus lisible en Swift |
| Mot de passe actuel incorrect | 400, et non 401 | L'app traite 401 comme une session expirée et renverrait vers la connexion |
| Jetons émis avant un changement de mot de passe | Refusés en 401 : `iat` du jeton comparé à `password_changed_at`, à la seconde (même seconde acceptée) ; le changement renvoie un nouveau jeton ; un jeton sans `iat` est refusé | Décision de Slimane du 09/12 (constat I1 du contrôle de sécurité) : un jeton volé ne survit plus au changement de mot de passe. Pas de liste de jetons en base : la date suffit, et le compte est déjà relu à chaque requête |
| Identifiant inconnu dans le corps | 404 | Comme `noWorkshop` dans LineUp |
| Aliment de base modifié depuis l'app | 403 | Il est visible, donc pas « absent » ; seule l'administration le modifie |
| `DELETE` d'un aliment ou d'un type | Supprime ou archive selon l'usage, et le dit | Applique RG22 et RG46 en un seul appel |
| Repas depuis un favori | L'app lit le favori, préremplit, puis crée le repas avec `origin = favorite` | US14 veut un repas modifiable avant l'enregistrement. Un aliment archivé du favori est refusé (409) et signalé par `foodIsArchived` |
| Modification d'un repas | `PUT` de la liste complète ; une ligne avec `id` et quantité inchangée garde ses valeurs figées | RG25 distingue les lignes inchangées des lignes modifiées |
| Estimation sans consentement ni poids | 200 avec `kcal: null` et la raison | Même comportement que l'enregistrement, qui stocke `unknown` (RG31) |
| Imports de Santé | Un élément invalide est compté dans `rejected` et ne fait pas échouer le lot | Une séance de 11 h ne doit pas bloquer tout l'historique |
| Source des imports | L'app exclut aussi les échantillons dont la source est ZakFit (`HKSource.default()`), en plus du contrôle par `healthUUID` | Une séance écrite dans Santé dont le `healthUUID` s'est perdu ne revient pas en double (RG33, RG40) |
| Ordre des contrôles à la connexion | Mot de passe d'abord, statut ensuite | Un 403 ne doit pas révéler qu'un email existe (RG04) |
| Repas contenant un aliment archivé depuis | Une ligne existante reste modifiable, recalculée avec les valeurs actuelles ; seule une nouvelle ligne est refusée | Sinon un repas passé ne se corrige plus (US16, RG22) |
| Schémas de modification | Aucune valeur par défaut dans `FoodValues`, partagé par la création et la modification | Un champ absent d'un `PATCH` reste inchangé |
| Invariants des entrées | `oneOf` pour une ligne (grammes ou unités) et `if`/`then` pour l'objectif calorique (`manualKcal` selon le mode, grammes si `macrosCustom`) | L'état impossible est refusé par le schéma, pas seulement par le texte |
| Pesée du jour existante | 409, sauf `replaceExisting: true` ; une pesée importée ignorée ne compte pas | RG39 demande une confirmation avant de remplacer |
| Import d'une pesée sur un jour ignoré | Écartée (`skippedIgnored`) ; de même pour un `healthUUID` déjà porté par une pesée ignorée d'un autre jour. Un `healthUUID` déjà importé un autre jour est écarté (`skippedDuplicates`) | La pesée supprimée par l'utilisateur ne doit pas revenir (RG39) ; un objet de Santé ne donne qu'une pesée (RG33). Décision de Slimane du 04/12 (ces deux cas manquaient à l'OpenAPI) |
| Objectif d'activité modifié le jour de sa création | Modifié sur place | Clore la ligne donnerait `valid_to` avant `valid_from`, refusé par la base |
| Objectif « par séance » | Progression = meilleure séance du jour | RG37 ne précise pas l'agrégat |
| Suggestion pour un objectif en séances | Une séance de la durée moyenne de l'activité suggérée, 30 minutes sans historique | RG41 ne donne la formule que pour les kcal et les minutes |
| Filtre admin « objectif atteint » | Au moins un objectif d'activité atteint sur la dernière semaine ISO complète, en jours locaux du compte ; pour un objectif, seule la ligne valable le dimanche de cette semaine est évaluée | Le filtre sur l'objectif calorique dériverait de données de santé (RG45). Décision de Slimane du 04/12 : une ancienne cible plus basse, valable lundi et mardi, ne marque plus le compte « atteint », et les séances (`performed_on`) sont en jours locaux |
| Statistique « objectif calorique atteint » | Jour saisi dont le consommé est compris entre 90 et 110 % de la cible du jour, bornes incluses | Décision de Slimane du 30/11. Un jour très partiel, ou sous la cible en prise de masse, ne compte plus comme réussi |
| Tranches d'âge (RG47) | Trois tranches : `18-29`, `30-44`, `45+` (45 ans ou plus), toujours renvoyées dans cet ordre | Décision de l'orchestrateur, identique au générateur de démo ; des tranches plus fines seraient souvent masquées avec peu de comptes |
| Masquage RG47 | Groupe vide (0) affiché ; groupe de 1 à 4 masqué ; si un seul l'est, le plus petit des autres groupes non vides aussi ; total sous 5 : répartition masquée | Un 0 ne désigne personne ; sans le masquage secondaire, le groupe masqué se déduit par soustraction du total |
| Utilisateur actif (admin) | Au moins une connexion dans la plage | Seule mesure prévue par RG53 |
| Dates des filtres admin (inscription, journal) | Jours UTC, sur `created_at` pour les inscriptions et sur `performed_at` pour `from` et `to` du journal, alors que `From`/`To` sont décrits ailleurs comme des jours locaux | L'administrateur n'a pas de fuseau dans le modèle. Décision de Slimane du 04/12 pour le journal |
| Alcool | Mention `contains_alcohol`, pas une incompatibilité | Aucune règle ne lie l'alcool à un régime (RG21) |
| Réglages de rappel | Créés à l'inscription, activés à 18:00 ; un réglage absent est recréé à la volée, au `GET` comme au `PATCH` : cette lecture peut écrire | Un réglage par type et par utilisateur (RG42), toujours présent. Décision de Slimane du 04/12 pour la recréation |
| Référentiels pour le back-office | Lus sous `/appios` | Évite de dupliquer des routes en lecture seule |
| Précision des valeurs pour 100 g | Renvoyées à la précision de la colonne, pas à 2 décimales | Décision de Slimane du 03/12. Arrondir ferait perdre des valeurs de CIQUAL (0,0027 g deviendrait 0) et l'app ne retrouverait plus les calculs de l'API |
| Compatibilité sans consentement santé | Le profil de santé n'est pas lu : aucun conflit n'est calculé, un aliment vérifié est `compatible`, un aliment non vérifié reste `unverified` | Décision de Slimane du 03/12. RG10 interdit de lire le profil sans consentement ; c'est la définition du schéma `Compatibility` |
| Estimation au-delà de 5 000 kcal | Ramenée à 5 000, avec l'état `estimated` | Décision de Slimane du 03/12. 5 000 est la borne de RG31 et de la base ; 10 h de corde à sauter à 70 kg donnent 7 560 kcal. La valeur est alors sous-estimée |
| Retrait du consentement et séances ignorées | Le retrait efface aussi les séances importées marquées ignorées. Après un nouveau consentement, une séance supprimée peut revenir à l'import | Décision de Slimane du 03/12 : RG11 (effacement, minimisation) l'emporte sur RG33. Garder une trace demanderait de changer le schéma |
| Ordre des lignes d'un repas ou d'un favori | Triées par nom français de l'aliment, puis par identifiant | Le schéma ne garde pas l'ordre de saisie ; l'ordre reste stable d'un appel à l'autre |
| Code CIQUAL dans les listes | `ciqualCode` (chaîne, `null` pour un aliment personnalisé) dans un résultat de recherche (`FoodSummary`), une ligne de repas (`MealItem`, donc aussi l'historique du jour et la liste des repas) et une ligne de favori (`FavoriteItem`) | Décision de Slimane du 07/12 (Q9 bis) : l'app affiche l'illustration `ciqual-<code>` sans lire la fiche de chaque aliment. Champ ajouté, rien ne casse |
| Bornes des valeurs reçues | Contrôlées sur la valeur envoyée, avant l'arrondi à la précision de la colonne | 0,995 g est refusé (minimum 1 g), au lieu d'être enregistré à 1 g |
| Objectif calculé devenu impossible à calculer | La cible reste celle de la dernière version, sans nouvelle version ni refus ; `GET /calorie-goal` renvoie alors `computation: null` en mode `computed` (le texte disait « `null` en mode manual ») | Décision de Slimane du 04/12. Une pesée supprimée ou un champ du profil vidé ne doit pas faire perdre la cible ; le calcul reprend à la prochaine donnée complète |
| Date d'une version créée par une pesée passée | Datée du jour local courant, pas du jour de la pesée | Décision de Slimane du 04/12. Les bilans des jours passés restent figés (RG52) |
| Changement de mode de l'objectif calorique | Crée ou met à jour la version du jour, dans les deux sens, même à cible et macros égales | Décision de Slimane du 04/12 (amendement de C4). RG52 cite le changement de mode ; sinon un retrait du consentement pouvait effacer toutes les versions, ou laisser une version `manual` à un objectif calculé |
| Cible d'un jour sans version | La plus ancienne version, à partir du jour local de création du compte ; avant, `null`. `calorieTarget.effectiveFrom` peut alors être postérieur à `date` | Décision du 02/12, bornée par celle de Slimane du 04/12 : un jour où le compte n'existait pas n'a pas d'objectif |
| Grammes envoyés avec `macrosCustom: false` | Ignorés, sans 400 | Écart accepté par Slimane le 04/12 : les grammes sont alors calculés par l'API (RG36) |
| Plage partielle (pesées, énergie active) | Sans `to` : jusqu'au plus tard d'aujourd'hui et de `from`. Sans `from` : la durée par défaut (30 jours, ou 1 jour) qui finit à `to`. L'historique de l'objectif filtre sans limite de 366 jours | Écart accepté par Slimane le 04/12. Les versions sont peu nombreuses ; une plage incomplète garde un sens |
| Avertissement d'âge de l'objectif | `age_outside_formula_range` hors de 19 à 78 ans (Mifflin-St Jeor) ; l'estimation d'une séance garde 19 à 59 ans (Compendium adulte) | Hypothèse C6 du 04/12 : chaque avertissement suit la plage de sa propre formule (RG12) |
| `targetValue` d'un objectif d'activité | 2 147 483 647 au plus (400 au-delà) | Écart accepté par Slimane le 04/12 : borne de la colonne `INT`, le contrat ne donnait que le minimum |
| Alertes de macros (RG41) | Au-delà de 110 % : à toute heure. Sous 80 % : à partir de 18 h locale, ou pour un jour passé | Hypothèse C12 du 04/12. Un excès est déjà acquis le matin ; un manque ne l'est qu'en fin de journée |
| « Il te manque X g » | Une recommandation par macro sous son objectif, à partir de 18 h (l'exemple du tableau de bord est corrigé : trois recommandations) | Écart accepté par Slimane le 04/12 : RG41 vise toute macro, l'exemple n'en montrait qu'une |
| Activité suggérée (RG41) | La plus pratiquée dans la catégorie de l'objectif (toutes si vide), hors séances ignorées et types archivés, la plus récente à égalité ; sans historique, la marche rapide (17200) si elle compte pour l'objectif, sinon aucune suggestion | Décision de Slimane du 04/12. Une séance de yoga ne doit pas être suggérée pour un objectif de cardio |
| `daysWithTarget` et `targetKcal` de l'historique | Seulement les jours de la plage qui ont une cible et au moins un repas | Décision de Slimane du 04/12. Un jour sans repas n'a rien à comparer à sa cible ; c'est ce que montrait l'exemple |
| « Jours dans l'objectif » de l'historique | Pas de champ : l'app compare `consumed.kcal` à `targetKcal` jour par jour (`groupBy=day`), de 90 à 110 % bornes incluses | Écart accepté par Slimane le 04/12. La règle est la même que la statistique, écrite une seule fois dans l'API |
| Jour d'historique et RG09 | `GET /history/days/{date}` renvoie toujours les données du compte du jeton, jamais de 404 | Amendement de RG09 par Slimane le 04/12 : le chemin ne porte qu'une date, il ne peut pas désigner le jour d'un autre compte |
| Administrateur face à un compte administrateur | Bloquer, suspendre ou supprimer un compte de rôle `admin` : 409, soi-même compris. Réactiver un administrateur suspendu reste permis | Décision de Slimane du 04/12. Un administrateur ne sanctionne pas un pair ; la réactivation répare une erreur |
| Unité ajoutée à un aliment de base archivé | 409 (code ajouté à `POST /backoffice/foods/{foodID}/portions`) ; le `PATCH` reste permis, c'est lui qui désarchive | Écart accepté par Slimane le 04/12 : on ne complète pas un aliment qui n'est plus proposé |
| Unité d'un aliment de base | `labelEn` obligatoire, `provenance` enregistrée ; pour un aliment personnel, `labelEn` vide recopie `labelFr` et `provenance` est ignorée | Hypothèse C9 du 04/12 : RG49 demande les deux langues dans le référentiel |
| Somme des macros d'un aliment de base | Jusqu'à 100,5 g ; un aliment personnel reste à 100 g | Hypothèse C10 du 04/12. Les arrondis de CIQUAL dépassent 100 g (huile d'olive : 100,15 g) |
| Journal d'une suppression d'unité de base | Action `update` sur l'aliment | Hypothèse C15 du 04/12 : l'`ENUM` du journal n'a pas de cible « unité » |
| `compatibility` au back-office | `null` dans `FoodDetail` | Hypothèse C8 du 04/12 : l'administrateur n'a pas de profil de santé ; le schéma admettait déjà `null` |
| MET d'un type d'activité | 1 à 999,9, une décimale au plus (400 sinon) | Écart accepté par Slimane le 04/12 : la colonne `DECIMAL(4,1)` arrondirait un MET qui « ne se modifie jamais » |
| Objectif d'activité de la semaine (statistique) | Évalué sur chaque semaine ISO close avec la seule ligne valable le dimanche (ou celle de son dernier jour s'il a été supprimé avant) ; période close dans les jours locaux du compte | Décision de Slimane du 04/12. Un objectif modifié en cours de semaine comptait deux fois ; c'est l'objectif que le tableau de bord montre ce dimanche-là |
| Séries des statistiques | Chaque point couvre une période entière (jour, semaine ou mois), même coupée par la plage ; la somme des points peut dépasser le total | Hypothèse C7 du 04/12, comme l'exemple (`periodStart` 26/10 pour `from` 01/11). L'historique de l'app, lui, coupe à la plage |
| `byStatus` des statistiques | Statut effectif : un blocage échu compte `active`. La liste des comptes montre le statut stocké jusqu'à la requête suivante du compte | Écart accepté par Slimane le 04/12 : RG06 lève le blocage à son échéance ; la levée en base reste paresseuse |
| `byCategory` des statistiques | Toutes les catégories, même à 0, par nombre de séances décroissant puis par code | Choix accepté par Slimane le 04/12 : compatible avec le schéma, le graphique garde ses catégories |
| `calorieGoalModes` des statistiques | Comptés à l'instant de la requête, pas sur la plage | Choix accepté par Slimane le 04/12 : le mode n'a pas d'historique hors des versions |
| `masked` d'une répartition | Vrai seulement si la répartition entière est masquée (`total: null`) ; un masquage partiel se lit sur les groupes | Choix accepté par Slimane le 04/12 |
| Âge des répartitions | Année en cours UTC moins l'année de naissance | Choix accepté par Slimane le 04/12 : l'administrateur n'a pas de fuseau |
| Export CSV | RFC 4180 (guillemets, guillemets doublés), lignes terminées par CRLF ; apostrophe devant une cellule qui commence par `=`, `+`, `-`, `@`, une tabulation ou un retour chariot | Décision de Slimane du 04/12 (tabulation et retour chariot ajoutés d'après l'OWASP). L'exemple YAML de l'OpenAPI montre des LF |

## 6. Table de correspondance des séances de Santé (validée le 08/12)

RG33 demande une table fixe dans l'API, qui associe un type de séance de Santé (`HKWorkoutActivityType`) à un code du Compendium du référentiel. **Proposition, à valider par Slimane** :

| Santé | Code | Type ZakFit |
|---|---|---|
| `walking` | 17190 | Marche modérée |
| `hiking` | 17080 | Randonnée |
| `running` | 12050 | Course modérée |
| `cycling` | 01010 | Vélo loisir |
| `swimming` | 18240 | Natation |
| `rowing` | 02071 | Rameur |
| `elliptical` | 02048 | Elliptique |
| `highIntensityIntervalTraining` | 02214 | HIIT |
| `jumpRope` | 15551 | Corde à sauter |
| `traditionalStrengthTraining`, `functionalStrengthTraining` | 02054 | Musculation |
| `crossTraining` | 02035 | Circuit training |
| `yoga` | 02175 | Yoga |
| `pilates` | 02105 | Pilates |
| `soccer` | 15610 | Football |
| `basketball` | 15055 | Basket |
| `tennis` | 15675 | Tennis |
| `socialDance`, `cardioDance` | 03025 | Danse |
| `boxing` | 15110 | Boxe (sac) |

Tout autre type est écarté et compté dans `skippedUnmapped`.

## 7. Points à valider et limites

- **Table de Santé** : la correspondance de la section 6 a été validée telle quelle par Slimane le 08/12. Elle ramène la course, le vélo et la marche à une seule intensité, et écarte des types fréquents (`coreTraining`, `flexibility`, `stairClimbing`, `mixedCardio`) ; choisir l'intensité d'après la vitesse moyenne reste possible.
- **Taille des lots d'import** : les 3 routes d'import de Santé acceptent un corps de 256 Ko au plus (`HealthImportBody.maxSize`). La limite par défaut de Vapor, 16 Ko, refusait en 413 un lot d'environ 100 séances, bien en dessous des 500 permis (relecture du 08/12, décision de Slimane).
- **Statistique « objectif calorique atteint »** : tranché le 30/11 par Slimane. Un jour compte comme atteint quand le consommé est compris entre 90 et 110 % de la cible du jour, bornes incluses (par exemple de 2 196 à 2 684 kcal pour 2 440). La même règle sert à l'historique de l'app (« jours dans l'objectif »).
- **Limite de RG47** : les répartitions sont calculées sur les comptes au consentement actif, à l'instant de la requête. Avec peu de comptes, un administrateur qui compare deux appels, avant et après le consentement d'une personne qu'il voit dans la liste, peut déduire sa tranche d'âge, son sexe et son orientation (attaque par différence). Le masquage ne l'empêche pas. Parade possible : calculer les répartitions sur un instantané hebdomadaire.
