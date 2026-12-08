import Foundation
import Synchronization
import UserNotifications

// Rappels en notifications locales (RG42, décision Q3) : un rappel quotidien par type activé, à son heure.
// Rien ne part au serveur : les réglages viennent de l'API, la programmation reste sur l'iPhone.
protocol NotificationScheduler: Sendable {
    // Bouton « Autoriser les notifications » (22:431). Renvoie true si l'utilisateur accepte.
    func requestAuthorization() async -> Bool
    // Remplace tous les rappels ZakFit par ceux des réglages activés.
    func schedule(_ settings: [ReminderSetting]) async
    // Déconnexion, suppression du compte : plus aucun rappel.
    func cancelAll() async
}

struct LocalNotificationScheduler: NotificationScheduler {
    // Préfixe des identifiants : seuls les rappels ZakFit sont retirés.
    static let identifierPrefix = "zakfit.reminder."

    static func identifier(for kind: ReminderKind) -> String {
        identifierPrefix + kind.rawValue
    }

    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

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

    func cancelAll() async {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ReminderKind.allCases.map(Self.identifier(for:)))
    }
}

#if DEBUG
// Faux programmateur : garde les rappels programmés en mémoire.
final class FakeNotificationScheduler: NotificationScheduler {
    private struct State {
        var scheduled: [ReminderKind: ReminderTime] = [:]
        var authorizationRequests = 0
    }

    private let state = Mutex(State())
    private let grantsAuthorization: Bool

    init(grantsAuthorization: Bool = true) {
        self.grantsAuthorization = grantsAuthorization
    }

    var scheduled: [ReminderKind: ReminderTime] { state.withLock { $0.scheduled } }
    var authorizationRequests: Int { state.withLock { $0.authorizationRequests } }

    func requestAuthorization() async -> Bool {
        state.withLock { $0.authorizationRequests += 1 }
        return grantsAuthorization
    }

    func schedule(_ settings: [ReminderSetting]) async {
        state.withLock { state in
            state.scheduled = Dictionary(uniqueKeysWithValues: settings.filter(\.isEnabled).map { ($0.kind, $0.time) })
        }
    }

    func cancelAll() async {
        state.withLock { $0.scheduled = [:] }
    }
}
#endif
