# ZakFit — maquettes Figma et conformité

Fichier Figma : https://www.figma.com/design/tRrUF0D6qPWAY0oC9zKV62

Ce document relie chaque cas d'utilisation (voir `01-analyse-fonctionnelle.md`) aux écrans qui le montrent. Les noms d'écrans sont ceux des cadres Figma.

## 1. Organisation du fichier

| Page | Contenu |
|---|---|
| Components | Logo, 42 icônes nommées comme les SF Symbols, composants iOS (boutons, verre, champs, listes, barre d'onglets, anneaux, lignes d'aliment et d'activité) et composants web du back-office |
| iOS — Onboarding | Bienvenue, inscription, connexion, erreurs, questionnaire de démarrage, pages légales |
| iOS — App | Les cinq onglets et leurs écrans secondaires |
| iOS — Dark | Les écrans principaux en mode sombre |
| Back-office | Connexion, tableau de bord, utilisateurs, aliments, types d'activité |
| Food pictures | 202 illustrations d'aliments du référentiel, une par code CIQUAL (`Food/ciqual-…`, 96 × 96), générées avec l'IA de Figma |

Les pages Cover, Foundations et Activity pictures sont vides.

**Design system :**
- **Couleurs du logo,** mesurées sur le cahier des charges : orange `#ED792F` et gris `#5A5A5A`.
- **Variables :** chaque couleur existe en clair et en sombre.
- **Contrastes,** vérifiés selon le WCAG :
  - le bouton principal est orange avec un texte sombre (6:1) ;
  - le texte orange des liens est foncé en clair (5:1) ;
  - le texte secondaire est à 5,2:1.
- **Illustrations d'aliments :** 22 composants `Food/…` (dont les trois repas favoris et deux aliments de démonstration), générés avec l'IA de Figma dans le style des ingrédients de Bon App' (fond transparent, valables en clair et en sombre). Chaque ligne d'aliment les affiche dans une tuile, par la propriété « Picture » du composant Food Row.
- **Polices :** Inter et Nunito remplacent SF Pro dans Figma, qui ne sait pas l'afficher par l'outil. L'app utilise la police système.

**Chiffres des maquettes :**
- Tous les écrans de l'app suivent le profil de démonstration de Zak LeBoss (`donnees/outils/generer_demo.py`) :
  - objectif de 2 440 kcal ;
  - macros de 92, 293 et 100 g ;
  - allergie aux arachides, régime sans porc.
- Les valeurs des aliments et des activités viennent de `donnees/aliments.csv`, `donnees/portions.csv` et `02-formules.md`.

## 2. Application iOS

| Cas d'utilisation | Priorité | Écrans |
|---|---|---|
| UC01 S'inscrire | I | Welcome, Sign up, Sign up — Errors |
| UC02 Se connecter | I | Log in, Log in — Error (message générique, RG04) |
| UC03 Questionnaire de démarrage | I | Onboarding — Profile, Activity, Diet and allergens, Calculated goal, Manual goal, Permissions |
| UC04 Donner son consentement santé | I | Onboarding — Health consent |
| UC28 Retirer son consentement santé | I | Withdraw health consent (effets de RG11) |
| UC05 Gérer son profil | I | Goals and settings (réglages) ; le formulaire reprend celui du démarrage |
| UC06 Se déconnecter | I | Goals and settings |
| UC07 Supprimer son compte | I | Delete account (mot de passe et confirmation, RG43) |
| UC08 Ajouter une activité | I | Add activity |
| UC09 Estimer les calories d'une activité | M | Add activity (estimation en MET net, mention « estimé ») |
| UC10 Consulter, filtrer et trier ses activités | I | Activities (catégorie, période, durée minimale, tri) |
| UC11 Modifier ou supprimer une activité | I | Activities — Swipe actions |
| UC12 Rechercher un aliment | I | Food search (incompatibles masqués, RG21 ; avertissement RG51) |
| UC13 Créer un aliment personnalisé | I | Custom food (contrôle de cohérence, RG18 ; visible par son auteur seul, RG19) |
| UC14 Ajouter un repas | I | Meal editor, Food detail (grammes ou unités, RG20) |
| UC15 Partir d'un repas favori | M | Favorite meals |
| UC16 Analyser la photo d'un plat | M | Photo meal — Proposal (RG28) |
| UC17 Gérer ses repas favoris | M | Meal editor (« Enregistrer comme favori »), Meals — Meal actions |
| UC18 Consulter les repas d'une journée | I | Meals (jour précédent et suivant, total face à l'objectif) |
| UC19 Modifier ou supprimer un repas | I | Meals — Meal actions |
| UC20 Objectif calorique et macros | I | Onboarding — Calculated goal, Manual goal, Goals and settings |
| UC21 Objectifs d'activité | I | Goals and settings, Add activity goal (RG37) |
| UC22 Enregistrer une pesée | I | Weight (« Ajouter la pesée du jour », une par jour, RG39) |
| UC29 Voir la courbe des pesées | M | Weight (1 mois, 3 mois, 1 an) |
| UC23 Tableau de bord | I | Dashboard (anneau des calories, anneaux des macros, kcal brûlées, objectif de la semaine, recommandation RG41) |
| UC24 Historique | I | History (semaine ou mois, graphique), History — Date range (date ou plage), Day detail |
| UC25 Rappels et messages | I | Onboarding — Permissions, Reminders (un réglage par rappel, 18 h par défaut, RG42) |
| UC26 Synchroniser avec Santé | M | Onboarding — Permissions, Goals and settings (« App Santé : connectée »), mentions « Santé » dans les séances et les pesées |
| UC27 Exporter son historique en CSV | B | Non maquetté. Dans l'app, une feuille native ouverte depuis Historique (période, contenu, partage) |

**Mode sombre :** Dashboard, Meals, Food detail, Activities et Goals and settings existent en sombre. Les autres écrans utilisent les mêmes variables et passent en sombre sans retouche.

### Écarts décidés le 07/12 (écran Repas)

Ces écarts viennent des décisions de Slimane du 07/12, complétées le 08/12. L'app les suit. Figma n'est pas encore corrigé.

- **Pas d'heure de repas (Q1).** L'API ne garde que le jour. Une carte affiche « Petit-déjeuner · 427 kcal ». L'éditeur affiche une ligne « Date » (« Quand » jusqu'au 10/12).
- **Recherche (Q5) :**
  - deux pastilles seulement : « Tous » et « Mes aliments ». Pas de « Récents » ni de « Base CIQUAL » ;
  - un résultat affiche « Pour 100 g », sans unité ;
  - l'app compte les aliments masqués par un 2e appel à l'API, et affiche ce nombre ;
  - l'interrupteur des incompatibles est placé au-dessus des résultats ;
  - avant toute saisie (10/12), une carte « Cherche ton aliment » montre où taper, avec huit idées à toucher (Riz, Pâtes, Pain…). Figma montre « Récents » à cette place. Non maquetté.
- **Puces de la fiche aliment :** pas de puce « Végétarien ». Seuls s'affichent les allergènes, les conflits avec le profil et les avis.
- **Unités :** l'unité se choisit dans un menu, et non par un libellé fixe comme « Tranche (32 g) ».
- **Favoris (08/12, Q4 et Q10) :**
  - « Partir d'un favori » s'ouvre par le « + » de l'écran Repas, qui propose « Nouveau repas » et « Partir d'un favori » (un choix depuis le 10/12, un menu avant). Figma n'a pas de lien vers Favorite meals ;
  - « Enregistrer comme favori » (menu d'un repas) ouvre une alerte de nom, préremplie « <Type> du <JJ/MM> ». Elle n'est pas maquettée ;
  - renommer et supprimer un favori passent par un menu « … » sur chaque favori. Ils ne sont pas maquettés.
- **Aliment personnalisé (08/12, Q3) :**
  - « Créer un aliment personnalisé » est sous les résultats de la recherche, comme dans Figma ; « Créer » ouvre ensuite la fiche du nouvel aliment ;
  - le formulaire ajoute les fibres, l'alcool et le groupe, tous facultatifs ;
  - les étiquettes sont des interrupteurs sur l'écran, et les allergènes se choisissent dans une feuille. Figma n'a qu'une rangée pour chacun ;
  - le contrôle RG18 affiche aussi un texte d'échec, avec l'écart toléré ;
  - un aliment personnalisé se supprime depuis sa fiche. Ce n'est pas maquetté.

### Écarts du bonus photo (09/12, écran Photo meal — Proposal)

L'app suit le plan du 09/12 pour la photo. Figma n'est pas corrigé.

- **Accès :** le bouton « Photo » est dans l'éditeur d'un nouveau repas, à côté de « Ajouter un aliment ». Figma le place dans les en-têtes Aujourd'hui et Repas. Il n'est montré que sur iOS 27, si le modèle d'Apple sait lire une image.
- **Titre :** « Photo d'un plat », et non « Repas en photo ».
- **Avant l'analyse :** un écran de choix avec « Prendre une photo » (appareil photo, si l'iPhone en a un ; aucune maquette n'a ce bouton) et « Choisir une photo » (photothèque), plus une note de confidentialité. Pendant l'analyse, la photo s'affiche avec « Annuler l'analyse ». Ces états ne sont pas maquettés.
- **Après l'analyse :** la photo est relâchée (RG28). L'en-tête affiche une icône et le nom du plat vu, et non la photo.
- **Aucune présélection :** Figma montre des aliments déjà choisis (saumon, riz, brocolis) avec « ≈ g · touche pour ajuster ». L'app affiche le nom vu par le modèle, « 200 g estimés », puis jusqu'à trois résultats de la recherche. L'utilisateur coche le bon aliment.
- **Recherche dans la ligne :** chaque ligne a un champ « Autre nom à chercher », prérempli avec le nom vu, et un bouton « Chercher » (jusqu'à cinq résultats). Sans résultat, la ligne dit « Aucun aliment trouvé pour « … ». Cherche un autre nom, ou retire la ligne. » Non maquetté.
- **Grammes :** un champ par ligne, et non un réglage à toucher.
- **Pas de « Ajouter un aliment oublié »** dans la feuille : l'aliment s'ajoute ensuite dans l'éditeur, par la recherche habituelle.
- **Bouton :** « Ajouter au dîner » (ou au repas choisi) ajoute les lignes au brouillon, sans enregistrer. Figma dit « Valider et ajouter au dîner ». L'enregistrement reste le bouton de l'éditeur.
- **Note :** « Analyse faite sur l'appareil… », sans le nom d'Apple Intelligence, et « appareil » au lieu d'« iPhone » (l'app tourne aussi sur iPad).
- **Erreurs :** un seul message et deux sorties, « Choisir une autre photo » et « Saisir à la main ». Non maquetté.

## 3. Back-office web

| Cas d'utilisation | Priorité | Écrans |
|---|---|---|
| UC30 Se connecter au back-office | B | Back-office — Log in, Back-office — Log in refused (RG44) |
| UC31 Lister, rechercher et filtrer les utilisateurs | B | Back-office — Users (statut, inscription, activités, objectif atteint ; aucune donnée de santé, RG45) |
| UC32 Bloquer, suspendre ou réactiver | B | Back-office — Users (badges de statut, menu de ligne) |
| UC33 Supprimer un utilisateur | B | Back-office — Users delete confirmation (RG43, RG48) |
| UC34 Gérer les aliments de base | B | Back-office — Foods (archivage d'un aliment déjà utilisé, RG46) |
| UC35 Gérer les types d'activité | B | Back-office — Activity types (MET non modifiable, RG29) |
| UC36 Tableau de bord global | B | Back-office — Dashboard (répartitions de moins de 5 personnes masquées, RG47 ; jours dans l'objectif entre 90 et 110 %) |

## 4. Limites connues

- **Non maquettés, à cause de leur priorité :**
  - l'export CSV (UC27, priorité B) ;
  - le journal des actions d'administration, présent dans le menu du back-office ;
  - les formulaires d'ajout et de modification du back-office.
- **Écrans déduits d'un autre :**
  - la vue Mois de l'historique est une variante de la vue Semaine ;
  - la modification du profil reprend les formulaires du démarrage.
- **Prototype :** deux parcours, parce qu'un lien Figma ne peut pas changer de page.
  - « Onboarding » part de Welcome, sur la page iOS — Onboarding. Il passe par l'inscription, la connexion, le consentement et le questionnaire jusqu'aux autorisations, et ouvre les pages légales (26 liens).
  - « App » part de Dashboard, sur la page iOS — App. Il couvre les 5 onglets, les feuilles (repas, séance, objectif, période), les retours et les menus (82 liens).
  - Les écrans d'erreur et les écrans sombres sont des états à consulter : ils n'ont pas de liens.
