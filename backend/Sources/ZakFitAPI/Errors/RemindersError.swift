import Vapor

/// Erreurs des réglages de rappel (RG42)
enum RemindersError: Error {
    case invalidKind
    case invalidSendTime
    case emptyUpdate
    case nullField(String)
}

extension RemindersError: AbortError {
    var status: HTTPResponseStatus { .badRequest }

    var reason: String {
        switch self {
        case .invalidKind: "Le type de rappel vaut workout_reminder, weigh_in_reminder, motivation ou evening_encouragement."
        case .invalidSendTime: "L'heure d'envoi (sendTime) est une heure locale au format hh:mm, de 00:00 à 23:59."
        case .emptyUpdate: "Aucun champ à modifier : isEnabled ou sendTime."
        case .nullField(let name): "Le champ \(name) ne peut pas être vide."
        }
    }
}
