# ZakFit

ZakFit is a nutrition and fitness tracking app for iPhone. Users log their meals from a food database, record their workouts, set calorie and activity goals, and follow their progress on a dashboard and in a history. All data lives in a MariaDB database behind a Vapor REST API, so it is the same on every device. Administrators manage users and reference data from a separate web back-office.

The project documentation (analysis, data model, API contract, architecture) is written in French, in [docs/conception](docs/conception).

## Features

**iOS app**

- **Meals:** search the 302 foods taken from the CIQUAL 2025 table, enter quantities in grams or in portions, create custom foods. Calories and macros are computed by the API. Diet and allergen filters warn about incompatible foods.
- **Favorite meals:** save a meal and start a new one from it.
- **Activities:** 24 activity types from the Compendium of Physical Activities, with calories estimated from MET values when they are not entered. Filters and sorting.
- **Apple Health (HealthKit):** with the user's health consent, workouts, weight and active energy are imported from Health without duplicates, and workouts and weigh-ins entered in ZakFit are written to Health.
- **Goals:** a calorie goal computed from the profile (Mifflin-St Jeor) or entered by hand, macros, and activity goals. Each change is kept as a new version.
- **Dashboard:** today's totals against the goals, charts, alerts and an activity suggestion.
- **History and statistics:** week and month views, a date or a date range, the detail of a day, the weight curve.
- **Reminders:** local notifications, scheduled from the API data.
- **Guest tour:** visitors can explore the real screens on sample data, without an account. Nothing is sent to the API; any save invites them to sign up.
- **Meal photo (iOS 27 only):** on a new meal, the user takes a photo with the camera or chooses one from the photo library. Apple's on-device model (Foundation Models) names the foods it sees and estimates their weight. This is only a proposal: the user picks each food through the normal search and can correct the grams. The photo never leaves the iPhone and is never written to disk; only the validated foods are sent to the API.
- English and French.

**Web back-office (administrators)**

- Users: list, search, filter, block, suspend, reactivate, delete. No individual health data is shown.
- Base foods and activity types: create, edit, delete (an item already in use is archived instead).
- Global dashboard: distributions of fewer than 5 people are hidden.
- Log of administration actions.

## Stack and architecture

| Part | Technology |
|---|---|
| iOS app | SwiftUI, Swift 6 (strict concurrency), iOS 26 minimum. MVVM as taught in class: views, `@Observable` view models, concrete Services (one `struct` per domain, no protocol) over a single `APIClient`, and two shared Stores (`SessionStore`, `HealthImportStore`). HealthKit, Swift Charts, Foundation Models (iOS 27), Keychain for the token |
| API | Vapor 4, Fluent with the MySQL driver, hand-written SQL (SQLKit) for statistics, JWT (HS256), bcrypt, Gatekeeper rate limit on `/auth`, CORS, Swagger UI |
| Database | MariaDB 10.4, encrypted at rest (InnoDB encryption) |
| Back-office | HTML, CSS and vanilla JavaScript, no framework, no build step |

```
iPhone app ──HTTP + JSON──┐
                          ├──> Vapor API ──Fluent + SQL──> MariaDB
Web back-office ──fetch───┘
```

- The server database is the source of truth. The app only keeps the token, in the Keychain; it does not work offline.
- Routes: `/auth/...` are public, `/appios/...` need a token, `/backoffice/...` need a token and the administrator role (re-read from the database on every request).

Details: [docs/conception/06-architecture.md](docs/conception/06-architecture.md) (layers, middlewares, services, principles) and [docs/conception/05-contrat-api.md](docs/conception/05-contrat-api.md) (every route, errors, pagination). The OpenAPI file is [docs/conception/api/openapi.yaml](docs/conception/api/openapi.yaml).

## Repository layout

| Path | Content |
|---|---|
| [backend/](backend) | Vapor API ([backend/README.md](backend/README.md)) |
| `backend/Sources/ZakFitAPI/` | `Controllers`, `DTOs`, `Models`, `Migrations`, `Middleware`, `Services`, `Errors`, `Commands`, `JWT`, `Support` |
| `backend/Tests/ZakFitAPITests/` | API tests (VaporTesting, Swift Testing) |
| `backend/Public/docs/` | Swagger UI, served at `/docs/` |
| `backend/scripts/` | `enable-mariadb-encryption.sh` (encryption at rest on XAMPP) |
| `backend/.env.example` | List of environment variables, without values |
| [ios/](ios) | Xcode project `ZakFit.xcodeproj`, scheme `ZakFit` |
| `ios/ZakFit/` | App source. `Core`: app entry, tabs, session. One folder per feature (`Auth`, `Onboarding`, `Dashboard`, `Meals`, `Activities`, `Goals`, `History`, `Profile`), each with `View`, `ViewModel` and, when the feature has its own types, `Model`. `Services`: `APIClient`, Keychain, one Service per domain, DTOs, sample data, HealthKit, notifications, photo analysis. `Components`: reusable views and theme. `Resources`: images and string catalogs |
| `ios/ZakFitTests/`, `ios/ZakFitUITests/` | Unit tests (Swift Testing) and UI tests (XCTest) |
| `ios/Config/ZakFit.xcconfig` | Build settings, including `API_BASE_URL` |
| [backoffice/](backoffice) | Web back-office ([backoffice/README.md](backoffice/README.md)): `pages/`, `js/`, `css/`, `assets/`, `tests/` |
| [docs/conception/](docs/conception) | Design documents `01` to `07` (see [Documentation](#documentation)) |
| `docs/conception/diagrammes/` | draw.io diagrams: use cases, Merise and UML class diagram |
| `docs/conception/sql/` | `01-schema.sql`, `02-referentiels.sql` (reference data), `03-donnees-demo.sql` (fictitious demo data) |
| `docs/conception/modele/` | `generer.py` (generates the SQL scripts and the Fluent migrations from one model), `tester_sql.py` (database constraint tests) |
| `docs/conception/donnees/` | Food base (`aliments.csv`, `portions.csv`), its build tools and the demo data generator |
| `docs/conception/api/` | `openapi.yaml` and its checker `check_openapi.rb` |

## Getting started

### Requirements

- macOS with **Xcode 27** (iOS 27 SDK, needed to build the photo feature; the app itself runs on iOS 26 and later).
- A **Swift 6.3** toolchain or later for the API (`swift-tools-version:6.3`; the one in Xcode works).
- **MariaDB 10.4** or later. XAMPP works; so does any MariaDB or MySQL-compatible server reachable from the Mac.
- **Python 3** to serve the back-office and to regenerate the demo data, **Node.js** to run the back-office tests.

### 1. Database

1. Start MariaDB (with XAMPP: `sudo /Applications/XAMPP/xamppfiles/xampp startmysql`).
2. Create two databases in `utf8mb4_unicode_ci`: the main one and a separate one for the tests. Create an account for the API and grant it all privileges on both.
3. Optional: turn on encryption at rest with `sudo bash backend/scripts/enable-mariadb-encryption.sh`, then restart MariaDB. See [backend/README.md](backend/README.md#encryption-at-rest). The project also runs without it.

The schema is created by the API migrations in the next step. The same schema exists as a plain script, [docs/conception/sql/01-schema.sql](docs/conception/sql/01-schema.sql), generated from the same model; use one or the other on a given database, not both.

### 2. API

```bash
cd backend
cp .env.example .env        # then fill in the values; .env is ignored by git
swift build
swift run ZakFitAPI migrate --yes     # schema + reference data (CIQUAL foods, portions, allergens, Compendium activities)
swift run ZakFitAPI serve --hostname 0.0.0.0 --port 8080
```

Environment variables (names only; see the comments in [backend/.env.example](backend/.env.example)):

| Variable | Use |
|---|---|
| `DATABASE_HOST`, `DATABASE_PORT`, `DATABASE_NAME`, `DATABASE_USERNAME`, `DATABASE_PASSWORD` | Main database |
| `TEST_DATABASE_NAME` | Test database. It is emptied by the tests, and the API refuses to start in test mode if it equals `DATABASE_NAME` |
| `JWT_SECRET` | Token signing key. The API refuses to start if it is missing or shorter than 32 bytes (for example, generate one with `openssl rand -base64 48`) |
| `CORS_ALLOWED_ORIGIN` | Back-office origins, comma-separated. Default: `http://localhost:5500` and `http://127.0.0.1:5500` |
| `DEMO_PASSWORD` | Password given to every demo account when the demo data is generated |
| `DATABASE_TLS` | `true` only if MariaDB requires TLS |
| `SQL_DIRECTORY`, `OPENAPI_PATH` | Optional, to move the SQL scripts or the OpenAPI file |

Check that it runs:

- `GET http://localhost:8080/health`: service and database status.
- `http://localhost:8080/docs/`: Swagger UI.

### 3. Demo data (optional, needed for the back-office)

The demo data contains a demo user with six weeks of history, 18 other users (so the admin statistics make sense) and one administrator. All of them use `@example.com` addresses; the administrator's address is in the header of `docs/conception/sql/03-donnees-demo.sql`. Public sign-up never creates an administrator, so the back-office needs this data.

The repository only holds bcrypt hashes of the demo password, not the password. To get accounts you can sign in with, regenerate the file with your own password, set to the reference date of the day you test (otherwise some dates are in the future, and the API refuses future entries):

```bash
cd docs/conception
export DEMO_PASSWORD   # set it first: 8 characters at least, with a letter and a digit
python3 -I donnees/outils/generer_demo.py --date-reference YYYY-MM-DD
cd ../../backend
swift run ZakFitAPI seed-demo            # load the demo accounts
swift run ZakFitAPI seed-demo --revert   # remove them and all their data
```

The generator hashes the password with XAMPP's `htpasswd`. Without XAMPP, pass another `htpasswd` that supports bcrypt with `--htpasswd /usr/sbin/htpasswd`. More in [docs/conception/donnees/README.md](docs/conception/donnees/README.md#données-de-démonstration).

### 4. iOS app

1. Open `ios/ZakFit.xcodeproj` in Xcode and select the `ZakFit` scheme.
2. The API address comes from `API_BASE_URL` in [ios/Config/ZakFit.xcconfig](ios/Config/ZakFit.xcconfig), copied into the Info.plist. It is `http://localhost:8080` by default, which works in the **simulator** with the API running on the same Mac.
3. On a **real iPhone**, the phone and the Mac must be on the same network. Start the API with `--hostname 0.0.0.0`, set `API_BASE_URL` to the Mac's local IP address, and choose your own team under *Signing & Capabilities*. In an `.xcconfig` file `//` starts a comment, so keep the `$()` trick of the existing line: `http:/$()/<Mac IP>:8080`. The app allows plain HTTP only on the local network (`NSAllowsLocalNetworking`) and asks for local network access on first launch.
4. Run. You can sign up, sign in with a demo account, or choose the guest tour.

The meal photo button only appears on iOS 27, on a device where Apple's model is available and can read images.

### 5. Back-office

1. The API must be running.
2. From the repository root:

   ```bash
   python3 -m http.server 5500 --bind 127.0.0.1 --directory backoffice
   ```

3. Open **http://127.0.0.1:5500** (use this exact address: it must match an origin allowed by the API's CORS).
4. Sign in with an administrator account. Other accounts are refused.

The API address used by the back-office is set in one place, [backoffice/js/config.js](backoffice/js/config.js). It currently points to port **8090**, while the iOS app and the commands above use **8080**: change `API_BASE` there, or start the API with `--port 8090`, so that both match.

## Tests

| Part | Command | Notes |
|---|---|---|
| API | `cd backend && swift test` | Needs MariaDB and `TEST_DATABASE_NAME` in `backend/.env`. The test database is migrated and reverted for each test; the main database is never touched |
| iOS | `xcodebuild test -project ios/ZakFit.xcodeproj -scheme ZakFit -destination 'platform=iOS Simulator,name=iPhone 17'` | Or ⌘U in Xcode. Use any installed simulator. About 200 unit tests of pure logic (calculations, formatting, validation, DTO encoding and decoding), plus the Services and `APIClient` against stubbed HTTP responses (`ios/ZakFitTests/Support/StubAPI.swift`). There are no fakes. 3 UI tests cover the welcome screen and the guest tour, without the API. Business rules are tested by the API tests |
| Back-office | `node --test backoffice/tests/*.test.js` | Pure modules (errors, formatting, requests, session, statistics, validation), no browser needed |
| Database constraints | `python3 -I docs/conception/modele/tester_sql.py "mariadb -u <account> <test database>"` | On a scratch database loaded with `01-schema.sql` and `02-referentiels.sql`. It writes and deletes rows |
| OpenAPI file | `ruby docs/conception/api/check_openapi.rb docs/conception/api/openapi.yaml` | Checks references and structure |

One iOS test file uses the simulator's real Health store: [ios/ZakFitTests/HealthKitLiveTests.swift](ios/ZakFitTests/HealthKitLiveTests.swift). It is skipped unless `ZAKFIT_HEALTHKIT_LIVE` is set (pass `TEST_RUNNER_ZAKFIT_HEALTHKIT_LIVE=1` to `xcodebuild`); the comment at the top of the file explains it.

## Documentation

All in [docs/conception](docs/conception), in French.

| Document | Content |
|---|---|
| [01-analyse-fonctionnelle.md](docs/conception/01-analyse-fonctionnelle.md) | Actors, use cases (UC01 to UC37) with priorities, user stories, business rules (RG01 onward), non-functional requirements and accepted deviations |
| [02-formules.md](docs/conception/02-formules.md) | Calculations: resting energy, activity level, calorie goal, macros, meal values, MET, activity types, with references |
| [03-dictionnaire.md](docs/conception/03-dictionnaire.md) | Data dictionary (Merise), table by table |
| [04-mcd-mld-mpd.md](docs/conception/04-mcd-mld-mpd.md) | Merise conceptual, logical and physical models (MariaDB 10.4 choices) |
| [05-contrat-api.md](docs/conception/05-contrat-api.md) | API contract: conventions, all routes, route-to-table map, hand-written SQL, choices, Health workout mapping |
| [06-architecture.md](docs/conception/06-architecture.md) | API and iOS architecture, design principles, the meal photo flow |
| [07-maquettes.md](docs/conception/07-maquettes.md) | Figma mockups: the link to the Figma file is at the top of the document, then the map from each use case to its screens and the gaps between the mockups and the app |
| [diagrammes/cas-utilisation.drawio](docs/conception/diagrammes/cas-utilisation.drawio) | UML use case diagram (one diagram) |
| [diagrammes/modelisation.drawio](docs/conception/diagrammes/modelisation.drawio) | Pages *MERISE - DD*, *MERISE - MCD*, *MERISE - MLD* and *UML - D.Classes* (class diagram) |
| [sql/](docs/conception/sql) | Physical model as SQL, reference data and demo data |
| [api/openapi.yaml](docs/conception/api/openapi.yaml) | OpenAPI contract, also shown by Swagger UI at `/docs/` |
| [donnees/README.md](docs/conception/donnees/README.md) | Food base: selection, diet and allergen labels, portions, sources and licences, demo data |

The `.drawio` files open in [draw.io](https://app.diagrams.net) or its desktop app.

## Known limits and choices

From [01-analyse-fonctionnelle.md](docs/conception/01-analyse-fonctionnelle.md#écarts-assumés), [05-contrat-api.md](docs/conception/05-contrat-api.md#7-points-à-valider-et-limites) and [07-maquettes.md](docs/conception/07-maquettes.md#4-limites-connues).

- **Local only, no HTTPS.** The app reaches the API over the local network in plain HTTP. HTTPS is optional in the brief and left out.
- **MariaDB 10.4 instead of MySQL,** the database used in class; Fluent's MySQL driver works with it.
- **Local notifications instead of server push:** there is no public server for push notifications. The app schedules reminders from the API data.
- **No offline mode and no local cache:** the server database is the single source of truth. Screens group their data into one call instead.
- **Out of scope:** weight goal and weight reminders (the weight curve is kept), PDF export, micronutrients, automatic goal progression, the brief's advanced administration features (section 6.4).
- **CSV export** (a bonus): the share button in History opens an export sheet (period, content), which calls `GET /appios/export` and hands the file to the iOS share sheet.
- **Activity MET values cannot be edited** by an administrator, because the Compendium's terms forbid changing them; a new activity type can be created instead.
- **No "users with a weight-loss goal" filter in the back-office:** that is health data, which administrators never see.
- **Generic food labels:** diet and allergen labels describe a typical recipe and do not replace the packaging. Halal and kosher cannot be checked; only pork, alcohol and meat are labelled.
- **Health import:** running, cycling and walking map to a single intensity each, and some Health workout types are not imported.
- **Admin statistics** hide groups of fewer than 5 people, but with very few accounts, comparing two requests could still reveal one person's group (documented, not fixed).
- **Encryption key on the same disk** as the data in this local setup; in production it would live in a separate key vault.
- **Meal photo:** iOS 27 only, on a compatible device, from the camera or the photo library, for a new meal entered by hand (not from a favorite, not when editing). Not in the demo data.
- **iPad:** the app adapts its layout but has no dedicated screens.
- **Mockups:** a few screens differ from Figma after later decisions (meal editor, photo proposal); the gaps are listed in [07-maquettes.md](docs/conception/07-maquettes.md). CSV export, the admin log and the back-office forms are not mocked up.

## Data sources and licences

- **Nutrition values:** Anses. 2025. *Table de composition nutritionnelle des aliments Ciqual*. https://doi.org/10.57745/RDMHWY. Licence Ouverte / Open Licence Etalab 2.0: free reuse, provided the source is cited and the data is not altered. ZakFit uses a selection of 302 foods and some columns; values are kept as published. Anses is not associated with this app.
- **Portion weights:** U.S. Department of Agriculture, Agricultural Research Service. FoodData Central, SR Legacy (April 2018). Public domain (CC0 1.0).
- **Activities:** Herrmann SD et al., *2024 Adult Compendium of Physical Activities*, J Sport Health Sci 2024;13(1):6-12, https://pacompendium.com/. Free to use, including commercially, provided the site is cited and values are not changed and activities with different MET values are not merged. ZakFit keeps one Compendium code per activity type.

Details and how to rebuild the food files: [docs/conception/donnees/README.md](docs/conception/donnees/README.md#provenance-et-licences) and [docs/conception/02-formules.md](docs/conception/02-formules.md#7-types-dactivité-référentiel).

## Cryptography and post-quantum

Written in the context of the NSA advisory of December 2, 2026 and the Anthropic–OpenAI statement. A quantum computer threatens asymmetric cryptography (RSA, elliptic curves: Shor's algorithm). Against symmetric cryptography and hashes, it only speeds up brute force (Grover's algorithm), which a long enough key absorbs.

| Where | What | Kind | Exposure |
|---|---|---|---|
| API sign-in token | JWT signed with HS256 (HMAC-SHA-256). The API refuses to start if `JWT_SECRET` is shorter than 32 bytes | Symmetric | Not targeted |
| Passwords | bcrypt (Vapor's default hasher) | Hash | Not targeted |
| Database at rest | MariaDB InnoDB encryption, AES-256 key ([backend/README.md](backend/README.md#encryption-at-rest)) | Symmetric | Not targeted |
| Transport | Local HTTP during development. Database TLS optional (`DATABASE_TLS`) | Asymmetric key exchange, only once TLS is on | The one place concerned |

ZakFit's own code uses no asymmetric cryptography, so no code migration is needed. In a real deployment, HTTPS would be handled by the TLS stack (the system network stack on the iPhone, the reverse proxy on the server). That stack is where hybrid post-quantum key exchange (ML-KEM) gets turned on, so that recorded health data traffic cannot be decrypted later.

## Acknowledgements

ZakFit was built with the help of Claude Code, Anthropic's coding agent, and of every agent that worked on it from the first scoping day to the last commit. At the very end, the iOS code was simplified to the model taught in the course, so that every file can be read and explained.

I dedicate it to Claude and to all the agents that helped me along the way, and that will keep helping me in the future. This is not the end.
