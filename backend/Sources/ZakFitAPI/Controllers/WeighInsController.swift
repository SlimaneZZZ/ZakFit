import Fluent
import Foundation
import Vapor

/// /appios/weigh-ins : pesées saisies ou importées de Santé (UC22, UC26, UC29)
struct WeighInsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let weighIns = routes.grouped("weigh-ins")
        weighIns.get(use: index)
        weighIns.post(use: create)
        weighIns.on(.POST, "import", body: .collect(maxSize: HealthImportBody.maxSize), use: importWeighIns)
        weighIns.delete(":weighInID", use: delete)
    }

    // MARK: - Fonctions appios seules

    /// UC22, UC29, US20, RG39. Sans plage, les 30 derniers jours (aujourd'hui compris) ; 366 jours au plus.
    @Sendable
    func index(req: Request) async throws -> [WeighInResponseDTO] {
        let user = try req.auth.require(User.self)
        let today = LocalDate(req.application.clock.now(), in: user.zone)
        let range = try req.dayRange(today: today, defaultDays: 30)
        return try await WeighInService.list(user: user, from: range.from, to: range.to, on: req.db)
    }

    /// UC22, US20, RG10, RG13, RG34, RG39, RG52. 201 si créée, 200 si la pesée du jour est remplacée.
    @Sendable
    func create(req: Request) async throws -> Response {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(CreateWeighInDTO.self)
        let outcome = try await WeighInService.create(dto, user: user, now: req.application.clock.now(), on: req.db)
        return try await outcome.weighIn.encodeResponse(status: outcome.replaced ? .ok : .created, for: req)
    }

    /// UC26, US24, RG10, RG13, RG33, RG39. Un élément invalide ne fait pas échouer le lot.
    @Sendable
    func importWeighIns(req: Request) async throws -> WeighInImportResultDTO {
        let user = try req.auth.require(User.self)
        let dto = try req.content.decode(ImportHealthWeighInsDTO.self)
        return try await WeighInService.importWeighIns(dto, user: user, now: req.application.clock.now(), on: req.db)
    }

    /// UC22, RG09, RG33, RG39. Pesée saisie supprimée, pesée importée ignorée ; 204 dans les deux cas.
    @Sendable
    func delete(req: Request) async throws -> HTTPStatus {
        let user = try req.auth.require(User.self)
        try await WeighInService.delete(weighInID: try req.uuidParameter("weighInID"), user: user,
                                        now: req.application.clock.now(), on: req.db)
        return .noContent
    }
}
