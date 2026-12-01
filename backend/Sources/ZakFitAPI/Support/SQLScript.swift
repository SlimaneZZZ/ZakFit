import Fluent
import SQLKit
import Vapor

/// Exécute un script SQL généré (docs/conception/sql), instruction par instruction.
/// Une instruction se termine par un point-virgule en fin de ligne ; les lignes de commentaire sont ignorées.
/// SET NAMES, START TRANSACTION et COMMIT sont ignorés : le pilote refuse SET en requête préparée,
/// la connexion est déjà en utf8mb4, et l'appelant ouvre lui-même la transaction.
enum SQLScript {
    private static let sessionStatements = ["SET NAMES", "START TRANSACTION", "COMMIT"]

    static func statements(of text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if current.isEmpty && (trimmed.isEmpty || trimmed.hasPrefix("--")) { continue }
            current += line + "\n"
            if trimmed.hasSuffix(";") {
                let statement = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !sessionStatements.contains(where: { statement.uppercased().hasPrefix($0) }) {
                    result.append(statement)
                }
                current = ""
            }
        }
        return result
    }

    static func run(file path: String, on database: any Database) async throws {
        guard let data = FileManager.default.contents(atPath: path), let text = String(data: data, encoding: .utf8) else {
            throw Abort(.internalServerError, reason: "Script SQL introuvable : \(path)")
        }
        let sql = database as! any SQLDatabase
        for statement in statements(of: text) {
            try await sql.raw(SQLQueryString(statement)).run()
        }
    }
}
