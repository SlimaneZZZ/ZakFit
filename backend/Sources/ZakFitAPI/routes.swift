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

    try app.register(collection: AuthController())
    let appios = app.appios()
    try appios.register(collection: ProfileController())
    try appios.register(collection: HealthConsentsController())
    try appios.register(collection: HealthProfileController())
    try appios.register(collection: ReferenceDataController())
    try appios.register(collection: FoodsController())
    try appios.register(collection: MealsController())
    try appios.register(collection: FavoriteMealsController())
    try appios.register(collection: ActivitiesController())
    try appios.register(collection: WeighInsController())
    try appios.register(collection: ActiveEnergyController())
    try appios.register(collection: CalorieGoalController())
    try appios.register(collection: ActivityGoalsController())
    try appios.register(collection: DashboardController())
    try appios.register(collection: HistoryController())
    try appios.register(collection: ReminderSettingsController())
    try appios.register(collection: ExportController())
    let backoffice = app.backoffice()
    try backoffice.register(collection: AdminUsersController())
    try backoffice.register(collection: BaseFoodsController())
    try backoffice.register(collection: AdminActivityTypesController())
    try backoffice.register(collection: AdminActionsController())
    try backoffice.register(collection: AdminStatsController())

    // Contrat OpenAPI, lu par Swagger UI sur /docs
    app.get("openapi.yaml") { req async throws -> Response in
        let path = Environment.nonEmpty("OPENAPI_PATH")
            ?? req.application.directory.workingDirectory + "../docs/conception/api/openapi.yaml"
        let response = try await req.fileio.asyncStreamFile(at: path)
        response.headers.contentType = HTTPMediaType(type: "application", subType: "yaml")
        return response
    }
}

extension Application {
    /// Groupe des routes de l'app iOS : jeton vérifié, puis compte relu en base (RG05, RG06)
    func appios() -> any RoutesBuilder {
        grouped("appios").grouped(JWTMiddleware(), AccountStatusMiddleware())
    }

    /// Groupe des routes du back-office : en plus, rôle administrateur relu en base (RG44)
    func backoffice() -> any RoutesBuilder {
        grouped("backoffice").grouped(JWTMiddleware(), AccountStatusMiddleware(), AdminMiddleware())
    }
}

struct HealthResponseDTO: Content {
    let status: String
    let database: String
    let time: Date
}
