import Fluent
import Foundation
import Vapor

/// /appios/export : export CSV d'une période (UC27, US25)
struct ExportController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        routes.get("export", use: index)
    }

    // MARK: - Fonctions appios seules

    /// UC27, US25, RG09, RG31, RG33, RG38. `from`, `to` (366 jours au plus, fin après le début) et `content`
    /// obligatoires, `lang` facultatif. Seules les données du compte du jeton sont exportées (RG09).
    @Sendable
    func index(req: Request) async throws -> Response {
        let user = try req.auth.require(User.self)
        guard let from = try req.queryLocalDate("from"), let to = try req.queryLocalDate("to") else {
            throw ExportError.rangeRequired
        }
        guard from <= to else { throw DateRangeError.order }
        guard from.days(to: to) < 366 else { throw DateRangeError.tooLong }
        guard let raw = req.queryText("content"), let content = ExportContent(rawValue: raw) else {
            throw ExportError.invalidContent
        }
        let lang = try req.queryLang()
        let csv = try await ExportService.csv(user: user, from: from, to: to, content: content, lang: lang, on: req.db)
        var headers = HTTPHeaders()
        headers.contentType = HTTPMediaType(type: "text", subType: "csv", parameters: ["charset": "utf-8"])
        headers.replaceOrAdd(name: .contentDisposition,
                             value: "attachment; filename=\"\(ExportService.fileName(from: from, to: to))\"")
        return Response(status: .ok, headers: headers, body: .init(string: csv))
    }
}
