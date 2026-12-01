import Fluent
import SQLKit
import Vapor

func routes(_ app: Application) throws {
    // État du service et de la base, pour vérifier une installation. La version de MariaDB n'est pas
    // renvoyée : elle aiderait un attaquant à chercher les failles connues de cette version.
    app.get("health") { req async throws -> HealthResponseDTO in
        let sql = req.db as! any SQLDatabase
        _ = try await sql.raw("SELECT 1 AS ok").first()
        return HealthResponseDTO(status: "ok", database: "ok", time: req.application.clock.now())
    }

    // Contrat OpenAPI, lu par Swagger UI sur /docs
    app.get("openapi.yaml") { req async throws -> Response in
        let path = Environment.nonEmpty("OPENAPI_PATH")
            ?? req.application.directory.workingDirectory + "../docs/conception/api/openapi.yaml"
        let response = try await req.fileio.asyncStreamFile(at: path)
        response.headers.contentType = HTTPMediaType(type: "application", subType: "yaml")
        return response
    }
}

struct HealthResponseDTO: Content {
    let status: String
    let database: String
    let time: Date
}
