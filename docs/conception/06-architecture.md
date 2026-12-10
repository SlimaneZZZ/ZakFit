# ZakFit — architecture

Version 1 du 27/11/2026. Partie iOS mise à jour le 10/12/2026, après la simplification de l'app.

L'architecture suit deux références :
- LineUp, projet précédent de la formation : ses conventions d'API (Vapor 4, Fluent, MariaDB, JWT) et son modèle d'app iOS (vues, ViewModels, Services et Stores) ;
- sept principes d'architecture retenus pour ce projet : SOLID, injection de dépendances, programmation par protocoles, états impossibles non représentables, immutabilité, *fail fast* et testabilité. Ils s'appliquent à l'API (§2.6) et à l'app, au niveau du cours (§3.7).

Le modèle de données est décrit dans `04-mcd-mld-mpd.md`, le diagramme de classes dans `diagrammes/modelisation.drawio` (page UML - D.Classes), et le contrat d'API dans `05-contrat-api.md` et `api/openapi.yaml`.

## 1. Vue d'ensemble

```mermaid
flowchart LR
    subgraph iPhone
        App[App iOS SwiftUI]
        HK[(App Santé<br>HealthKit)]
        FM[Modèle d'Apple<br>Foundation Models]
        KC[(Trousseau)]
    end
    BO[Back-office web<br>HTML, CSS, JS]
    API[API Vapor<br>REST + JWT]
    DB[(MariaDB<br>chiffrée au repos)]

    App -- HTTP sur le réseau local, JSON --> API
    BO -- fetch + CORS --> API
    API -- Fluent + SQL écrit à la main --> DB
    App <--> HK
    App --> FM
    App --> KC
```

- **La base du serveur fait foi.** L'app ne garde que le jeton, dans le Trousseau, sans cache de données. L'app ne fonctionne pas hors ligne.
- **Les photos du bonus ne quittent jamais l'iPhone.** L'analyse se fait sur l'appareil, et seuls les aliments validés partent à l'API (RG28).
- **Ce qui vient de Santé** passe par l'API, qui le copie sans doublon (RG33), avec le consentement (RG10).

## 2. API Vapor

### 2.1 Dossiers, sur le modèle de LineUp

```
backend/Sources/ZakFitAPI/
├── configure.swift      base (variables d'environnement), migrations, middlewares, CORS, Swagger
├── routes.swift         enregistrement des controllers
├── Controllers/         un RouteCollection par ressource
├── DTOs/<Ressource>DTOs Create…DTO, Update…DTO, …ResponseDTO, …QueryDTO
├── Models/              modèles Fluent, un par table ; Models/Enums pour les listes de valeurs
├── Migrations/          une migration par table, dans l'ordre du script MPD
├── Middleware/          JWTMiddleware, AccountStatusMiddleware, AdminMiddleware
├── Errors/              un enum par ressource, conforme à AbortError
├── Services/            règles et requêtes de chaque ressource, SQL écrit à la main compris (statistiques)
├── Support/             horloge injectée, jours locaux, aides communes
├── Commands/            commandes en ligne (données de démo)
└── JWT/                 UserPayload
```

### 2.2 Conventions

| Sujet | Règle | Origine |
|---|---|---|
| Routes | `/auth/...` publiques, `/appios/...` avec jeton, `/backoffice/...` avec jeton et rôle admin | LineUp |
| Ordre dans un controller | `boot`, fonctions transversales, fonctions appios seules, fonctions backoffice seules, helpers `private` en fin de fichier | Méthode de Slimane, LineUp |
| Erreurs | `throw MealsError.notFound`, jamais `Abort(...)` en dur ; 404 pour la ressource d'un autre (RG09), 409 pour un conflit d'état | Fiche de cours « Gestion des erreurs », LineUp |
| Écritures multiples | `req.db.transaction` (repas et lignes, retrait du consentement, suppression de compte) | LineUp |
| Listes | `paginate(for:)`, réponse `items` + `metadata`, 10 par page, 100 au plus (`app.fluent.pagination.pageSizeLimit = 100`, sinon Fluent accepte n'importe quelle taille) | LineUp, contrat |
| Données exposées | Toujours un DTO de réponse, jamais le modèle Fluent. `password_hash` ne sort jamais (RG03) | RG03, RG45 |
| Secrets | `.env` hors dépôt, `.env.example` sans valeur ; la clé JWT vient de l'environnement | Contrôle des secrets de LineUp |

### 2.3 Chaîne de middlewares d'une requête protégée

1. **CORS**, placé **avant** l'ErrorMiddleware, pour que les réponses d'erreur gardent leurs en-têtes. C'est un piège rencontré sur LineUp. Seule l'origine du back-office est autorisée.
2. **ErrorMiddleware** : transforme les erreurs `AbortError` en `{ "error": true, "reason": "..." }`.
3. **JWTMiddleware** (`AsyncMiddleware`, paquet `vapor/jwt` en version 4, comme LineUp) : vérifie la signature et l'expiration (7 jours) et renvoie 401 si le jeton est absent, invalide ou expiré (RG05). Le jeton ne porte que l'identifiant de l'utilisateur et sa date d'émission (`iat`), comparée par AccountStatusMiddleware à la date du dernier changement de mot de passe (RG08).
4. **AccountStatusMiddleware**, sur toutes les routes protégées, `/backoffice` compris : relit le compte en base, renvoie 401 si le jeton a été émis avant le dernier changement de mot de passe (RG08), 403 si le compte est bloqué ou suspendu, et lève tout seul un blocage dont la date de fin est passée (RG06). Il range le compte relu dans la requête (`req.auth.login(user)`).
5. **AdminMiddleware**, seulement sur `/backoffice` : renvoie 403 si le compte **relu en base** n'est pas administrateur (RG44). Contrairement au `StaffMiddleware` de LineUp, il ne lit jamais le rôle dans le jeton (RG05) : un rôle retiré prend effet tout de suite.

Les routes `/auth` passent en plus par un **limiteur de débit**, Gatekeeper, comme dans LineUp. Il freine les essais de mots de passe en série sur `/auth/login`.

### 2.4 Services, un rôle chacun (principe de responsabilité unique)

| Service | Rôle | Règles |
|---|---|---|
| `EnergyCalculator` | Dépense de repos (Mifflin-St Jeor), niveau d'activité, objectif calculé, plancher et plafond, kcal d'une séance en MET net, suggestion d'activité | 02-formules §1-3, §6, §8 ; RG31, RG34, RG41 |
| `NutritionRules`, `NutritionLines` | Valeurs figées d'une ligne, totaux d'un repas et d'un jour, contrôle RG18, macros proposées en grammes | RG18, RG24-RG26, RG36 |
| `CompatibilityService` | Compatibilité d'un aliment avec les régimes et les allergènes d'un utilisateur | RG16, RG17, RG21 |
| `GoalService` | Version de l'objectif à chaque changement, objectif d'un jour passé, versions des objectifs d'activité | RG37, RG52 |
| `ConsentService` | Donner ou retirer le consentement, et effacer ce que RG11 efface, en une transaction | RG10, RG11 |
| `AccountDeletionService` | Supprimer les repas, puis les favoris, puis le compte, en une transaction | RG43 |
| `ActivityService.importWorkouts`, `WeighInService.importWeighIns`, `ActiveEnergyService.importDays` | Import en lot de séances, de pesées et d'énergie active, sans doublon, avec la table de correspondance des types (`HealthWorkoutMapping`) | RG33, RG39, RG40 |
| `HistoryService`, `DashboardService`, `AdminStatsService` | Historique, tableau de bord, rapports et statistiques d'administration ; SQL écrit à la main (SQLKit) pour les statistiques, avec masquage des groupes de moins de 5 | RG47, p. 25-26 du cahier |

Les autres services suivent le même modèle, un par ressource (`MealService`, `FoodService`, `ExportService`, `AdminUserService`…).

Les controllers restent fins : ils décodent le DTO, appellent un service, puis renvoient un DTO. Le service contrôle les règles et lève l'erreur typée de la ressource (`ActivityGoalsError.alreadyCurrent`, par exemple).

### 2.5 Tests

- **VaporTesting et Swift Testing**, comme LineUp (`@Suite(.serialized)`), sur une base de test séparée (`TEST_DATABASE_NAME`), parce que les tests annulent leurs migrations. C'est un piège de LineUp.
- **À tester :** les formules, sur les exemples de `02-formules.md` ; chaque règle de sécurité (sans jeton, jeton expiré, compte bloqué, ressource d'un autre, non-admin) ; les filtres et les tris ; le retrait du consentement et la suppression de compte.
- **Les contraintes de la base** sont déjà vérifiées par `modele/tester_sql.py`, avec 47 cas interdits.

### 2.6 Migrations, injection, horloge et jours locaux

**Les migrations recréent tout le MPD.** Le constructeur de schéma de Fluent ne sait créer ni les contraintes CHECK, ni les colonnes générées PERSISTENT (`active_flag`, `category_key`, `current_flag`), ni les clés étrangères composées (`fk_meal_item_portion_food`), ni des précisions DECIMAL fines.
- Chaque migration crée sa table avec Fluent (colonnes et clé primaire), puis ajoute par du SQL écrit à la main (`(database as! any SQLDatabase).raw(...)`) les clés étrangères, les UNIQUE, les CHECK, les colonnes générées et les index, repris du modèle. Les clés et les UNIQUE passent par le SQL parce que Fluent remplace leur nom par une empreinte, alors que l'API s'appuie sur ces noms (par exemple `uq_user_email` pour répondre 409).
- Les migrations sont générées par `modele/generer.py`, la même source que `sql/01-schema.sql`, dans `backend/Sources/ZakFitAPI/Migrations/Schema/`.
- **Critère d'acceptation :** sur une base créée par les migrations, `modele/tester_sql.py` donne le même résultat que sur une base créée par le script, soit 47 refus.
- Les référentiels (`sql/02-referentiels.sql`) se chargent par une migration de données, les données de démo par une commande séparée.

**Injection côté API.** Les services sont des `enum` sans état, à fonctions statiques : ils reçoivent tout ce dont ils ont besoin en paramètres (le compte, la base `req.db`, l'instant `now`). La seule dépendance injectée est l'horloge, rangée dans `Application.storage` et lue par `req.application.clock`. Les tests passent par les routes, sur une base de test dédiée, avec une horloge fixe.

**Une horloge injectée.** Plusieurs règles dépendent de l'instant présent :
- la fin d'un blocage (RG06) ;
- les 18 ans (RG12) ;
- l'absence de date future (RG23, RG30) ;
- l'alerte de 18 h (RG41) ;
- la date d'effet d'une version d'objectif (RG52).

Elles lisent toutes `now()` dans un protocole `Clock` (`SystemClock` en production, `FixedClock` dans les tests), jamais `Date()` directement. L'app iOS n'a pas d'horloge injectée : elle lit `Date()`, et les règles qui dépendent de l'instant sont testées dans l'API.

**Jours locaux.** Les colonnes `DATE` (`eaten_on`, `performed_on`, `weighed_on`, `day`, `valid_from`, `valid_to`, `effective_from`) sont des jours, pas des instants.
- Côté Swift, API comme app, elles sont typées par une valeur `LocalDate` (année, mois, jour), encodée en `"AAAA-MM-JJ"` et jamais convertie en `Date`.
- Le passage d'un instant à un jour se fait à un seul endroit, avec le fuseau de l'utilisateur. Par exemple, pour `performed_on` : `LocalDate(instant, in: TimeZone(identifier: user.timeZone))`.
- Ainsi, aucun décalage d'un jour n'est possible au passage de minuit (RG38).

## 3. App iOS

### 3.1 Le modèle du cours

L'app suit le modèle iOS de LineUp, le projet du cours : des vues, des ViewModels, des Services concrets et des Stores. C'est le modèle vu en formation, et il se lit d'un trait : un écran mène à son ViewModel, puis à un Service, puis à une route de l'API.

### 3.2 Couches

```mermaid
flowchart TB
    V[Vues SwiftUI] --> VM[ViewModels<br>@Observable, @MainActor]
    V --> ST[Stores partagés<br>SessionStore, HealthImportStore]
    VM --> ST
    VM --> S[Services de l'API<br>MealService, ActivityService…]
    VM --> SYS[Services du système<br>HealthKitService, LocalNotificationScheduler,<br>MealPhotoAnalyzer]
    ST --> S
    S --> API[APIClient<br>URLSession async/await]
    API --> KC[KeychainService<br>Trousseau]
    SYS --> HK[HealthKit, UserNotifications,<br>Foundation Models]
```

| Couche | Rôle | Exemple |
|---|---|---|
| Vue | Affiche l'état et transmet les gestes. Crée son ViewModel avec les Services lus dans l'environnement. Lance les chargements par `.task` et `.refreshable`. | `Meals/View/MealsView.swift` |
| ViewModel | `@MainActor @Observable final class`. Prépare l'état de l'écran et appelle les Services en `async/await`, dans un `do … catch`. | `Meals/ViewModel/MealsViewModel.swift` |
| Service | `struct` concrète, sans protocole, une par domaine. Appelle `apiClient.request(path:method:query:body:)`, puis rend un modèle de l'app à partir du DTO. | `Services/MealService.swift` |
| APIClient | Ajoute le jeton, encode et décode le JSON, et transforme un statut HTTP en `AppError`. | `Services/APIClient.swift` |

Les Services du système parlent aux frameworks d'Apple : `KeychainService` (jeton), `HealthKitService` et `HealthImporter` (Santé), `LocalNotificationScheduler` (rappels), `MealPhotoAnalyzer` (photo).

L'état d'un chargement est un `LoadState` (`idle`, `loading`, `loaded`, `failed`). Un écran est donc dans un seul état à la fois.

### 3.3 Stores et injection

**Deux Stores** gardent l'état partagé par plusieurs écrans. Ce sont des `@MainActor @Observable final class`, comme dans LineUp.
- `SessionStore` (`Core/SessionStore.swift`) : le profil, `isRestoring`, `isLoggedIn`, `isGuest`, et les actions `restoreSession`, `login`, `register`, `logout`, `startGuestTour` et `leaveGuestTour`.
- `HealthImportStore` (`Core/HealthImportStore.swift`) : l'état de l'import Santé, partagé par l'écran App Santé et l'import automatique.

**Tout est créé une seule fois**, dans `ZakFitApp.init()` (`Core/ZakFitApp.swift`) : le `KeychainService`, l'`APIClient`, les Services et les deux Stores. Il n'y a pas de singleton `shared`.

**L'injection passe par l'environnement SwiftUI :**
- les Stores, avec `.environment(sessionStore)`, lus par `@Environment(SessionStore.self)` ;
- les Services, avec des clés `@Entry` (`Services/Services+Environment.swift`), lues par `@Environment(\.mealService)`. Les Services sont des `struct`, et `.environment(objet)` n'accepte que des classes `@Observable`. La valeur par défaut d'une clé sert aux aperçus SwiftUI.

**Le choix de l'écran** se fait dans le `body` de `ZakFitApp` : lancement, erreur avec « Réessayer », consentement, questionnaire, onglets (`isLoggedIn || isGuest`), sinon l'accueil. Un `.task` lance `restoreSession()`.

**Le rechargement** suit aussi le cours :
- `.task` à l'ouverture d'un écran, et `.refreshable` pour tirer vers le bas ;
- `onDismiss` à la fermeture d'une feuille (éditeur de repas, de séance, d'objectif) ;
- au retour au premier plan et après un import Santé, `ContentView` relit l'onglet affiché.

### 3.4 Visite sans compte (US34)

- « Découvrir l'app sans compte » appelle `startGuestTour()`. Il pose `isGuest` et un profil d'exemple. Le jeton n'est ni lu ni écrit.
- Chaque Service lit `isGuest`. En visite, une lecture rend les données d'exemple (`Services/SampleData/`), et une écriture lève `AppError.actionDenied`. Aucune requête ne part.
- Avant une écriture, l'écran appelle `sessionStore.canWrite()`. En visite, cette fonction ouvre l'alerte « Crée ton compte pour enregistrer » et renvoie faux.
- Santé, le fuseau horaire et les rappels ne tournent que pour un vrai compte (`isLoggedIn`, faux pendant la visite).
- Sans session, un Service se comporte comme en visite. Les aperçus SwiftUI et les tests d'interface s'en servent : ils n'ont pas besoin de faux.

### 3.5 Session expirée (401)

1. Sur une route protégée, un 401, ou un 403 « compte bloqué ou suspendu », fait effacer le jeton du Trousseau par `APIClient`. Il ne l'efface que s'il est encore celui qui a été envoyé : une réponse tardive ne touche pas au jeton d'une nouvelle connexion.
2. Le ViewModel reçoit l'`AppError` et appelle `session.handle(error)`.
3. `SessionStore` appelle `logout(notice:)` et l'app revient à l'écran de connexion, avec le message.

La requête n'est pas rejouée. Au lancement, `restoreSession()` suit la même règle. Un changement de mot de passe rend les anciens jetons invalides côté API (RG08).

### 3.6 Dossiers

Un dossier par fonctionnalité, avec `View/`, `ViewModel/` et, si la fonctionnalité a ses propres types, `Model/` (toutes sauf Auth). Le réseau suit LineUp.

```
ios/ZakFit/
├── Core/          ZakFitApp, ContentView (onglets), SessionStore, HealthImportStore, LaunchView, GuestTourBanner,
│                  types communs (AppError, LocalDate, LoadState, UserProfile…)
├── Auth/          accueil, connexion, inscription
├── Onboarding/    consentement, questionnaire
├── Dashboard/     Aujourd'hui
├── Meals/         repas, recherche, fiche aliment, favoris, aliment personnalisé, photo
├── Activities/    séances
├── Goals/         objectifs, poids
├── History/       historique, détail d'un jour
├── Profile/       compte, rappels, données de santé, App Santé
├── Services/      APIClient, KeychainService, un Service par domaine, DTO/, SampleData/,
│                  HealthKitService, HealthImporter, LocalNotificationScheduler, MealPhotoAnalyzer
├── Components/    composants réutilisables, Theme/ (couleurs, typographie)
└── Resources/     images, Localizable.xcstrings et InfoPlist.xcstrings (français, anglais)
```

Les tests sont dans `ios/ZakFitTests/` (à plat, plus `Support/`) et `ios/ZakFitUITests/`.

### 3.7 Les principes, appliqués

| Principe | Dans ZakFit |
|---|---|
| **Responsabilité unique (SOLID)** | Une vue affiche, un ViewModel prépare l'état de l'écran, un Service parle à l'API ou à un framework d'Apple, un Store garde l'état partagé. Pas de calcul nutritionnel dans les vues. |
| **Injection de dépendances** | Tout est créé dans `ZakFitApp.init()`, puis passé par l'environnement SwiftUI ou par l'initialiseur du ViewModel. Aucun singleton caché. |
| **Protocoles** | Comme dans le cours, l'app n'a pas de protocole par domaine : chaque Service n'a qu'une version, la vraie. La visite et les aperçus passent par le drapeau `isGuest`. L'API garde un protocole pour l'horloge (§2.6). |
| **États impossibles non représentables** | `enum LoadState<Value> { case idle, loading, loaded(Value), failed(AppError) }` remplace un trio `isLoading`, `data?`, `error?` qui peut se contredire. Même idée pour le mode de l'objectif calorique (`CalorieGoalMode` : `computed` ou `manual`) et l'état des kcal d'une séance (`KcalStatus` : `entered`, `estimated`, `unknown`). Le principe vaut aussi pour les lignes de repas, des deux côtés : la quantité est une `enum LineQuantity { case grams(Decimal), units(portionID: UUID, count: Decimal) }` (`NutritionLines.Quantity` dans l'API), plutôt que des champs facultatifs qui pourraient se contredire. |
| **Immutabilité** | Les modèles et les DTO sont des `struct` en `let`. Un ViewModel publie un nouvel état au lieu de modifier des objets partagés. |
| **Fail fast** | Validation à la saisie (formulaires), puis validation de l'API. Erreurs typées (`AppError` : `network`, `unauthorized`, `forbidden`, `notFound`, `conflict(reason:)`, `validation(reason:)`…) affichées clairement ; un jeton expiré renvoie à la connexion (§3.5). |
| **Testabilité** | Environ 200 tests Swift Testing sur la logique pure (calculs, formats, validation, encodage et décodage des DTO), et sur les Services et `APIClient` face à des réponses HTTP simulées (`ios/ZakFitTests/Support/StubAPI.swift`). Trois tests d'interface parcourent l'accueil et la visite. Les règles métier sont testées par les tests de l'API. |

### 3.8 Points techniques

- **Swift 6, concurrence stricte.** Les ViewModels et les Stores sont `@MainActor @Observable`. Les Services sont des `struct`. Les appels réseau se font en `async/await`. Un chargement lancé par `.task` est annulé par SwiftUI quand l'écran disparaît.
- **Jeton :** dans le Trousseau, jamais dans UserDefaults, plus exposé (le cahier dit « stockage local », p. 6). La déconnexion efface le jeton (RG08), comme un 401 (§3.5).
- **Réseau local :** l'API tourne en HTTP sur le Mac (pas de HTTPS, voir 01 §5). L'app déclare `NSLocalNetworkUsageDescription` et l'exception ATS `NSAllowsLocalNetworking`, limitée au réseau local, sans rien autoriser d'autre.
- **Back-office web :** le jeton est gardé en `sessionStorage`, et effacé à la fermeture de l'onglet. Les données sont insérées avec `textContent`, jamais `innerHTML`, contre l'injection de script (XSS).
- **Santé :** l'autorisation est demandée type par type. ZakFit lit les séances, l'énergie active et le poids, et écrit les séances saisies et les pesées. Il ignore ce qu'il a écrit lui-même (RG33).
- **Notifications locales :** reprogrammées après chaque saisie, d'après les données de l'API (RG42).
- **Bonus photo (UC16, RG28).** Le bouton « Photo » de l'éditeur n'existe qu'à la création d'un nouveau repas saisi à la main, et seulement si trois conditions sont réunies : iOS 27, le modèle d'Apple disponible (`SystemLanguageModel.default.availability`) et sa capacité de lecture d'image (`capabilities.contains(.vision)`). La décision tient dans `MealPhotoAnalyzer.isAvailable` (`Services/MealPhotoAnalyzer.swift`).
  - **Pas de photo pour un repas parti d'un favori, ni en modification** (décision de Slimane, 09/12). Un repas n'a qu'une seule origine (`manual`, `favorite` ou `photo`), et l'API n'accepte `estimatedG` que pour l'origine `photo`. Pour un aliment oublié dans un repas parti d'un favori, la recherche classique suffit.
  - **Image :** la photo vient de la photothèque, par `PhotosPicker`, ou de l'appareil photo, par `Meals/View/CameraPicker.swift`. Ce petit pont enveloppe `UIImagePickerController` d'UIKit, que SwiftUI n'offre pas, et n'est proposé que si l'iPhone a une caméra. La photo prise reste en mémoire. La vue (`Meals/View/MealPhotoView.swift`) lance l'analyse dans `.task(id:)` : une autre photo, « Annuler l'analyse » ou la fermeture de la feuille annulent la tâche. `MealPhotoAnalyzer.prepare` réduit la photo à 1 024 px au plus avec ImageIO, en mémoire. La photo n'est jamais écrite sur disque ni envoyée. Elle est affichée pendant l'analyse, puis relâchée (`image = nil`) avant la recherche des aliments.
  - **Analyse :** `MealPhotoAnalyzer.analyze` demande au modèle d'Apple (Foundation Models, `@Generable`, image jointe au prompt) le plat et chaque aliment vu, avec ses grammes estimés. Il n'y a pas de délai maximum : le modèle répond en 5 à 13 s, et l'utilisateur peut annuler. Tout échec donne un seul message, puis « Choisir une autre photo » ou « Saisir à la main ».
  - **Proposition** (`Meals/ViewModel/MealPhotoViewModel.swift`) : une ligne par aliment vu, « poulet · 200 g estimés ». Sous chaque ligne, les trois premiers résultats de la recherche d'aliments existante (`FoodService`, même règle que UC12) ; si le nom entier ne donne rien, son premier mot est cherché. Chaque ligne a aussi son champ de recherche, prérempli avec le nom vu : « Chercher » affiche jusqu'à cinq résultats pour un autre nom. Aucun aliment n'est présélectionné : l'utilisateur choisit, et une nouvelle recherche oublie l'aliment choisi. Un jeton expiré (401) pendant une recherche ferme la session (§3.5). Les grammes se corrigent et une ligne se retire. « Ajouter au repas » ne s'active que si chaque ligne gardée a un aliment et des grammes valides.
  - **Enregistrement :** les lignes rejoignent le brouillon de l'éditeur avec leurs grammes estimés (`MealLineInput.estimatedG`). Le repas passe alors en origine `photo`. Rien n'est envoyé avant la validation de l'éditeur. `estimatedG` part dans le `POST /meals` d'un repas photo seulement, jamais dans un `PUT`.
- **Langues :** catalogue `Localizable.xcstrings` en français et en anglais. Le nom d'un aliment est pris dans la langue de l'appareil (RG49).
- **iPad :** mise en page adaptative, sans écran dédié.

## 4. Exemple de parcours : ajouter un repas

```mermaid
sequenceDiagram
    actor U as Utilisateur
    participant V as MealEditorView
    participant VM as MealEditorViewModel
    participant S as MealService
    participant A as API /appios/meals
    participant D as MariaDB
    U->>V: choisit aliments et quantités
    V->>VM: addLine(food:quantity:)
    VM->>VM: totaux provisoires affichés
    U->>V: Enregistrer
    V->>VM: save()
    VM->>S: createMeal(draft, origin:)
    S->>A: POST (aliments, grammes ou unités)
    A->>A: valide (RG23, RG24), recalcule et fige les valeurs (RG25)
    A->>D: transaction : meal + meal_item
    A-->>S: 201, repas avec totaux
    S-->>VM: Meal
    VM-->>V: savedMeal, la feuille se ferme
    V->>V: onDismiss : l'écran Repas relit la journée
```

L'app affiche des totaux provisoires pendant la saisie, mais seules les valeurs calculées par l'API sont enregistrées (RG24). Les deux calculs utilisent les mêmes formules (`02-formules.md` §5).
