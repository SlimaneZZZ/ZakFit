import Fluent
import FluentMySQLDriver
import Vapor
import Gatekeeper
import JWT

func configure(_ app: Application) async throws {
    // Base de données. Les tests annulent leurs migrations : ils utilisent une base distincte.
    let mainDatabase = Environment.nonEmpty("DATABASE_NAME") ?? "zakfit"
    let databaseName: String
    if app.environment == .testing {
        databaseName = Environment.nonEmpty("TEST_DATABASE_NAME") ?? "zakfit_tests"
        // Les tests vident leur base à chaque fois : jamais sur la base principale
        guard databaseName != mainDatabase else {
            throw ConfigurationError.testDatabaseIsMainDatabase(databaseName)
        }
    } else {
        databaseName = mainDatabase
    }

    // TLS seulement si DATABASE_TLS=true (pas en local), avec vérification complète du certificat
    let tls: TLSConfiguration? = Environment.nonEmpty("DATABASE_TLS") == "true" ? .makeClientConfiguration() : nil
    app.databases.use(.mysql(
        hostname: Environment.nonEmpty("DATABASE_HOST") ?? "127.0.0.1",
        port: Environment.nonEmpty("DATABASE_PORT").flatMap(Int.init(_:)) ?? 3306,
        username: Environment.nonEmpty("DATABASE_USERNAME") ?? "zakfit",
        password: Environment.nonEmpty("DATABASE_PASSWORD") ?? "",
        database: databaseName,
        tlsConfiguration: tls
    ), as: .mysql)

    // Sans limite, Fluent accepte n'importe quelle taille de page
    app.fluent.pagination.pageSizeLimit = 100

    // Schéma (une migration par table), puis référentiels
    app.migrations.add(SchemaMigrations.all)
    app.migrations.add(SeedReferenceData(sqlDirectory: sqlDirectory(app)))
    // Évolutions du schéma, pour les bases déjà créées
    app.migrations.add(AddUserPasswordChangedAt())

    // Commande des données de démonstration : swift run ZakFitAPI seed-demo
    app.asyncCommands.use(SeedDemoCommand(), as: "seed-demo")

    // Jeton JWT signé en HS256, avec la clé du .env (RG05). Sans clé assez longue, l'API refuse de démarrer.
    guard let jwtSecret = Environment.nonEmpty("JWT_SECRET"), jwtSecret.utf8.count >= 32 else {
        throw ConfigurationError.missingJWTSecret
    }
    app.jwt.signers.use(.hs256(key: jwtSecret))

    // Horloge injectée, remplacée par une horloge fixe dans les tests
    app.clock = SystemClock()

    // CORS avant l'ErrorMiddleware : sinon les réponses d'erreur partent sans en-têtes CORS
    let origins = (Environment.nonEmpty("CORS_ALLOWED_ORIGIN") ?? "http://localhost:5500,http://127.0.0.1:5500")
        .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    let cors = CORSMiddleware(configuration: .init(
        allowedOrigin: .any(origins),
        allowedMethods: [.GET, .POST, .PUT, .PATCH, .DELETE, .OPTIONS],
        allowedHeaders: [.accept, .authorization, .contentType, .origin],
        cacheExpiration: 3600 * 24
    ))
    app.middleware = .init()
    app.middleware.use(cors)
    app.middleware.use(ErrorMiddleware.default(environment: app.environment))
    // 403 d'accès (bloqué, suspendu, réservé aux administrateurs) avec un code lisible par la machine
    app.middleware.use(AccessErrorMiddleware())
    // Swagger UI (Public/docs)
    app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory, defaultFile: "index.html"))

    // Cache mémoire pour Gatekeeper, appliqué aux routes /auth
    app.caches.use(.memory)
    app.gatekeeper.config = .init(maxRequests: 30, per: .minute)
    app.gatekeeper.keyMakers.use { _ in RemoteAddressKeyMaker() }

    try routes(app)
}

/// Dossier des scripts SQL générés (docs/conception/sql), relatif au dossier backend par défaut.
func sqlDirectory(_ app: Application) -> String {
    Environment.nonEmpty("SQL_DIRECTORY") ?? app.directory.workingDirectory + "../docs/conception/sql/"
}

enum ConfigurationError: Error, CustomStringConvertible {
    case testDatabaseIsMainDatabase(String)
    case missingJWTSecret

    var description: String {
        switch self {
        case .testDatabaseIsMainDatabase(let name):
            "TEST_DATABASE_NAME vaut « \(name) », comme DATABASE_NAME : les tests videraient la base principale."
        case .missingJWTSecret:
            "JWT_SECRET manque dans le .env, ou compte moins de 32 octets. Exemple : openssl rand -base64 48"
        }
    }
}
