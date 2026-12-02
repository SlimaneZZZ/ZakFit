import Foundation
@testable import ZakFitAPI
import VaporTesting
import Testing
import Fluent
import SQLKit

@Suite("Socle avec base de test", .serialized)
struct ZakFitAPITests {
    // Les tests lisent backend/.env (chemin déduit de ce fichier), sans dépendre du dossier de travail.
    // Une variable déjà définie dans l'environnement est conservée.
    static func loadEnvForTests() {
        let backend = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // ZakFitAPITests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // backend
        if let content = try? String(contentsOf: backend.appendingPathComponent(".env"), encoding: .utf8) {
            for line in content.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), let equal = trimmed.firstIndex(of: "=") else { continue }
                let key = trimmed[..<equal].trimmingCharacters(in: .whitespaces)
                let value = trimmed[trimmed.index(after: equal)...].trimmingCharacters(in: .whitespaces)
                if !key.isEmpty { setenv(key, value, 0) }
            }
        }
        let docs = backend.deletingLastPathComponent().appendingPathComponent("docs/conception")
        setenv("SQL_DIRECTORY", docs.appendingPathComponent("sql").path + "/", 0)
        setenv("OPENAPI_PATH", docs.appendingPathComponent("api/openapi.yaml").path, 0)
    }

    func withApp(_ test: (Application) async throws -> ()) async throws {
        Self.loadEnvForTests()
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await app.autoMigrate()
            // Une exécution interrompue peut avoir laissé des comptes : chaque test part d'une base sans compte
            try await Self.emptyAccounts(app)
            try await test(app)
            try await Self.emptyAccounts(app)
            try await app.autoRevert()
        } catch {
            try? await Self.emptyAccounts(app)
            try? await app.autoRevert()
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    /// Supprime tous les comptes de la base de test, avec leurs données. Sans cela, l'annulation des
    /// référentiels refuse de tourner, puisque des comptes pointent encore vers eux (SeedReferenceData).
    static func emptyAccounts(_ app: Application) async throws {
        let sql = app.db as! any SQLDatabase
        try await sql.raw("DELETE FROM admin_action").run()
        let ids = try await sql.raw("SELECT id_user FROM `user`").all().map { try $0.decode(column: "id_user", as: UUID.self) }
        for id in ids {
            try await AccountDeletionService.delete(userID: id, on: app.db)
        }
    }

    @Test("GET /health répond sans révéler la version de la base")
    func health() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "health", afterResponse: { res in
                #expect(res.status == .ok)
                let body = try res.content.decode(HealthResponseDTO.self)
                #expect(body.status == "ok")
                #expect(body.database == "ok")
                #expect(!res.body.string.contains("MariaDB"))
            })
        }
    }

    @Test("Les migrations créent les 26 tables du MPD et chargent les référentiels")
    func migrationsAndReferenceData() async throws {
        try await withApp { app in
            let sql = app.db as! any SQLDatabase
            let tables = try await sql.raw("""
                SELECT COUNT(*) AS n FROM information_schema.tables
                WHERE table_schema = DATABASE() AND table_name <> '_fluent_migrations'
                """).first()?.decode(column: "n", as: Int.self)
            #expect(tables == 26)
            let counts: [(String, Int)] = [("food", 302), ("food_portion", 150), ("allergen", 14), ("activity_type", 24), ("food_allergen", 257)]
            for (table, expected) in counts {
                let n = try await sql.raw("SELECT COUNT(*) AS n FROM \(unsafeRaw: table)").first()?.decode(column: "n", as: Int.self)
                #expect(n == expected, "\(table)")
            }
        }
    }

    @Test("Une contrainte CHECK ajoutée en SQL refuse une valeur interdite")
    func checkConstraintIsPresent() async throws {
        try await withApp { app in
            let sql = app.db as! any SQLDatabase
            // RG13 : taille de 100 à 250 cm. L'utilisateur est créé puis supprimé dans la même transaction.
            let error = await #expect(throws: (any Error).self) {
                try await app.db.transaction { db in
                    let s = db as! any SQLDatabase
                    try await s.raw("""
                        INSERT INTO `user` (id_user, last_name, first_name, email, password_hash, adult_declared_at, created_at, updated_at)
                        VALUES (UNHEX(REPLACE(UUID(),'-','')), 'Test', 'Check', 'check@example.com', REPEAT('x', 60), NOW(6), NOW(6), NOW(6))
                        """).run()
                    try await s.raw("""
                        INSERT INTO health_profile (id_health_profile, height_cm, updated_at, id_user)
                        SELECT UNHEX(REPLACE(UUID(),'-','')), 90, NOW(6), id_user FROM `user` WHERE email = 'check@example.com'
                        """).run()
                }
            }
            // C'est bien la contrainte de la taille qui refuse, pas une autre erreur
            #expect(String(reflecting: error).contains("ck_health_profile_height"))
            let left = try await sql.raw("SELECT COUNT(*) AS n FROM `user` WHERE email = 'check@example.com'").first()?.decode(column: "n", as: Int.self)
            #expect(left == 0)
        }
    }

    @Test("Les contraintes et les index portent les noms de 01-schema.sql, et les tables sa collation")
    func namesAndCollationMatchTheScript() async throws {
        try await withApp { app in
            let sql = app.db as! any SQLDatabase
            let script = try String(contentsOfFile: sqlDirectory(app) + "01-schema.sql", encoding: .utf8)
            func names(_ pattern: String) throws -> Set<String> {
                let regex = try NSRegularExpression(pattern: pattern)
                return Set(regex.matches(in: script, range: NSRange(script.startIndex..., in: script)).map {
                    String(script[Range($0.range(at: 1), in: script)!])
                })
            }
            // Les clés primaires s'appellent toujours PRIMARY dans MariaDB : on ne compare que les autres
            let expectedConstraints = try names(#"CONSTRAINT (\w+)"#).filter { !$0.hasPrefix("pk_") }
            let constraints = Set(try await sql.raw("""
                SELECT CONSTRAINT_NAME AS name FROM information_schema.TABLE_CONSTRAINTS
                WHERE CONSTRAINT_SCHEMA = DATABASE() AND CONSTRAINT_TYPE <> 'PRIMARY KEY' AND TABLE_NAME <> '_fluent_migrations'
                """).all().map { try $0.decode(column: "name", as: String.self) })
            #expect(constraints == expectedConstraints)
            #expect(constraints.contains("uq_user_email"))

            let expectedIndexes = try names(#"CREATE INDEX (\w+)"#)
            let indexes = Set(try await sql.raw("""
                SELECT DISTINCT INDEX_NAME AS name FROM information_schema.STATISTICS
                WHERE TABLE_SCHEMA = DATABASE() AND INDEX_NAME LIKE 'ix#_%' ESCAPE '#'
                """).all().map { try $0.decode(column: "name", as: String.self) })
            #expect(indexes == expectedIndexes)

            let wrongTables = try await sql.raw("""
                SELECT COUNT(*) AS n FROM information_schema.TABLES
                WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME <> '_fluent_migrations' AND TABLE_COLLATION <> 'utf8mb4_unicode_ci'
                """).first()?.decode(column: "n", as: Int.self)
            #expect(wrongTables == 0)
            let wrongColumns = try await sql.raw("""
                SELECT COUNT(*) AS n FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME <> '_fluent_migrations'
                  AND COLLATION_NAME IS NOT NULL AND COLLATION_NAME <> 'utf8mb4_unicode_ci'
                """).first()?.decode(column: "n", as: Int.self)
            #expect(wrongColumns == 0)
        }
    }

    @Test("Après seed-demo, les référentiels refusent de partir sans rien effacer ; seed-demo --revert les libère")
    func revertAfterDemoSeed() async throws {
        try await withApp { app in
            let sql = app.db as! any SQLDatabase
            func count(_ table: String) async throws -> Int? {
                try await sql.raw("SELECT COUNT(*) AS n FROM \(unsafeRaw: table)").first()?.decode(column: "n", as: Int.self)
            }
            try await app.db.transaction { db in
                try await SQLScript.run(file: sqlDirectory(app) + "03-donnees-demo.sql", on: db)
            }
            let referenceFoods = 302
            let foodsWithDemo = try await count("food") ?? 0
            let seed = SeedReferenceData(sqlDirectory: sqlDirectory(app))
            await #expect(throws: SeedError.self) { try await seed.revert(on: app.db) }
            // Tout ou rien : rien n'a été effacé
            #expect(try await count("food") == foodsWithDemo)
            #expect(try await count("activity_type_muscle_group") ?? 0 > 0)

            #expect(try await SeedDemoCommand.removeDemoAccounts(on: app.db) == 20)
            for table in ["user", "meal", "meal_item", "activity", "weigh_in", "admin_action", "health_profile"] {
                #expect(try await count(table) == 0, "\(table)")
            }
            // Les aliments personnels de la démo partent avec leur compte, les aliments CIQUAL restent
            #expect(try await count("food") == referenceFoods)
            // withApp annule ensuite toutes les migrations, référentiels compris
        }
    }

    @Test("LocalDate s'écrit et se relit dans une colonne DATE")
    func localDateInDateColumn() async throws {
        try await withApp { app in
            let sql = app.db as! any SQLDatabase
            let day = LocalDate(year: 2028, month: 2, day: 29)!
            let row = try await sql.raw("SELECT DATE(\(bind: day)) AS d, DATE('2026-12-01') AS literal").first()
            #expect(try row?.decode(column: "d", as: LocalDate.self) == day)
            #expect(try row?.decode(column: "literal", as: LocalDate.self) == LocalDate("2026-12-01"))
        }
    }

    @Test("Les tests refusent de tourner sur la base principale")
    func testDatabaseCannotBeTheMainOne() async throws {
        Self.loadEnvForTests()
        let saved = getenv("TEST_DATABASE_NAME").map { String(cString: $0) }
        setenv("TEST_DATABASE_NAME", Environment.nonEmpty("DATABASE_NAME") ?? "zakfit", 1)
        defer {
            if let saved { setenv("TEST_DATABASE_NAME", saved, 1) } else { unsetenv("TEST_DATABASE_NAME") }
        }
        let app = try await Application.make(.testing)
        await #expect(throws: ConfigurationError.self) { try await configure(app) }
        try await app.asyncShutdown()
    }

    @Test("GET /openapi.yaml sert le contrat")
    func openAPI() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "openapi.yaml", afterResponse: { res in
                #expect(res.status == .ok)
                #expect(res.body.string.hasPrefix("openapi: 3.1"))
            })
        }
    }
}
