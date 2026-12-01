import Gatekeeper
import Vapor

/// Clé de Gatekeeper tirée de l'adresse réelle de la connexion. La clé par défaut lit d'abord les en-têtes
/// Forwarded et X-Forwarded-For, que n'importe quel client peut écrire : en changeant l'en-tête à chaque
/// requête, il contournerait la limite. Derrière un proxy, il faudra lire l'en-tête posé par ce proxy seulement.
struct RemoteAddressKeyMaker: GatekeeperKeyMaker {
    func make(for req: Request) -> EventLoopFuture<String> {
        guard let ip = req.remoteAddress?.ipAddress else {
            return req.eventLoop.future(error: Abort(.forbidden, reason: "Unable to verify peer"))
        }
        return req.eventLoop.future("gatekeeper_" + ip)
    }
}
