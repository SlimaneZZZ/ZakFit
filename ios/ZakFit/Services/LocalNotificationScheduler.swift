import Foundation
import UserNotifications

// Rappels en notifications locales (RG42, décision Q3) : un rappel quotidien par type activé, à son heure.
// Rien ne part au serveur : les réglages viennent de l'API, la programmation reste sur l'iPhone.
struct LocalNotificationScheduler {
    // Préfixe des identifiants : seuls les rappels ZakFit sont retirés.
    static let identifierPrefix = "zakfit.reminder."

    static func identifier(for kind: ReminderKind) -> String {
        identifierPrefix + kind.rawValue
    }

    // Bouton « Autoriser les notifications » (22:431). Renvoie true si l'utilisateur accepte.
    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // Remplace tous les rappels ZakFit par ceux des réglages activés.
    func schedule(_ settings: [ReminderSetting]) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ReminderKind.allCases.map(Self.identifier(for:)))
        for setting in settings where setting.isEnabled {
            let content = UNMutableNotificationContent()
            content.title = "ZakFit"
            content.body = String(localized: setting.kind.notificationBody)
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: setting.time.hour, minute: setting.time.minute),
                repeats: true
            )
            let request = UNNotificationRequest(identifier: Self.identifier(for: setting.kind), content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    // Déconnexion, suppression du compte : plus aucun rappel.
    func cancelAll() async {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ReminderKind.allCases.map(Self.identifier(for:)))
    }
}
