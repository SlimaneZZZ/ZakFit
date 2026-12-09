import Vapor

/// Rend les 403 d'accès avec un code lisible par la machine, en plus du texte (recherche fiabilité § 2.4) :
/// `{"error":true,"reason":"Ton compte est suspendu.","code":"account_suspended"}`.
/// `blockedUntil` (AAAA-MM-JJ, fuseau de l'utilisateur) n'est présent que pour un blocage daté.
/// Placé juste après l'ErrorMiddleware : il voit les erreurs d'AccountStatusMiddleware, d'AdminMiddleware
/// et d'AuthController. Toute autre erreur est relancée telle quelle.
struct AccessErrorMiddleware: AsyncMiddleware {
    struct Body: Content {
        let error: Bool
        let reason: String
        let code: String
        let blockedUntil: LocalDate?
    }

    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        do {
            return try await next.respond(to: request)
        } catch let error as AccessError {
            guard let code = error.code else { throw error }
            // Même trace dans le journal qu'un 403 rendu par l'ErrorMiddleware
            request.logger.report(error: error)
            let response = Response(status: error.status)
            try response.content.encode(
                Body(error: true, reason: error.reason, code: code, blockedUntil: error.blockedUntilDay),
                as: .json
            )
            return response
        }
    }
}
