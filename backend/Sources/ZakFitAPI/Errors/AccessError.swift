import Foundation
import Vapor

enum AccessError: Error {
    case unauthorized
    case blocked(until: Date?, timeZone: String)
    case suspended
    case adminOnly
    case tooManyRequests
}

extension AccessError: AbortError {
    var status: HTTPResponseStatus {
        switch self {
        case .unauthorized: .unauthorized
        case .blocked, .suspended, .adminOnly: .forbidden
        case .tooManyRequests: .tooManyRequests
        }
    }

    var reason: String {
        switch self {
        case .unauthorized:
            "Session expirée. Reconnecte-toi."
        case .blocked(let until, let timeZone):
            if let until {
                "Ton compte est bloqué jusqu'au \(Self.day(until, in: timeZone))."
            } else {
                "Ton compte est bloqué."
            }
        case .suspended:
            "Ton compte est suspendu."
        case .adminOnly:
            "Accès réservé aux administrateurs."
        case .tooManyRequests:
            "Trop de tentatives. Réessaie plus tard."
        }
    }

    /// Code lisible par la machine, ajouté au 403 par AccessErrorMiddleware ; nil hors 403
    var code: String? {
        switch self {
        case .blocked: "account_blocked"
        case .suspended: "account_suspended"
        case .adminOnly: "admin_only"
        case .unauthorized, .tooManyRequests: nil
        }
    }

    /// Jour de fin d'un blocage daté, au fuseau de l'utilisateur (le même jour que le texte) ; nil sinon
    var blockedUntilDay: LocalDate? {
        guard case .blocked(let until?, let timeZone) = self else { return nil }
        return Self.localDay(until, in: timeZone)
    }

    /// Jour de fin du blocage, au format JJ/MM/AAAA, dans le fuseau de l'utilisateur
    private static func day(_ date: Date, in timeZone: String) -> String {
        let local = localDay(date, in: timeZone)
        return String(format: "%02d/%02d/%04d", local.day, local.month, local.year)
    }

    private static func localDay(_ date: Date, in timeZone: String) -> LocalDate {
        LocalDate(date, in: TimeZone(identifier: timeZone) ?? TimeZone(identifier: "Europe/Paris")!)
    }
}
