# ZakFit

Nutrition and fitness tracking app for iOS, built with SwiftUI, a Vapor REST API and MariaDB.

Work in progress — final delivery on December 11, 2026.

## Repository layout

| Folder | Content |
|---|---|
| `docs/` | Data dictionary, Merise models (MCD, MLD, MPD), UML diagrams, SQL script |
| `backend/` | Vapor API (JWT, Fluent, raw SQL for statistics), OpenAPI documentation |
| `ios/` | SwiftUI app (MVVM), HealthKit, Swift Charts |
| `backoffice/` | Admin web interface (HTML, CSS, vanilla JavaScript) |

## Cryptography and post-quantum

Written in the context of the NSA advisory of December 2, 2026 and the Anthropic–OpenAI statement. A quantum computer threatens asymmetric cryptography (RSA, elliptic curves: Shor's algorithm). Against symmetric cryptography and hashes, it only speeds up brute force (Grover's algorithm), which a long enough key absorbs.

| Where | What | Kind | Exposure |
|---|---|---|---|
| API sign-in token | JWT signed with HS256 (HMAC-SHA-256). The API refuses to start if `JWT_SECRET` is shorter than 32 bytes | Symmetric | Not targeted |
| Passwords | bcrypt (Vapor's default hasher) | Hash | Not targeted |
| Database at rest | MariaDB InnoDB encryption, AES-256 key ([backend/README.md](backend/README.md#encryption-at-rest)) | Symmetric | Not targeted |
| Transport | Local HTTP during development. Database TLS optional (`DATABASE_TLS`) | Asymmetric key exchange, only once TLS is on | The one place concerned |

ZakFit's own code uses no asymmetric cryptography, so no code migration is needed. In a real deployment, HTTPS would be handled by the TLS stack (the system network stack on the iPhone, the reverse proxy on the server). That stack is where hybrid post-quantum key exchange (ML-KEM) gets turned on, so that recorded health data traffic cannot be decrypted later.
