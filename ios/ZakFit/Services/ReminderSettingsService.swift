import Foundation

// Réglages des rappels (UC25, RG42) : un par type, toujours les quatre.
// Pendant la visite : les rappels coupés, et toute écriture refusée.
struct ReminderSettingsService {
    private let apiClient: APIClient
    private let sessionStore: SessionStore?

    init(apiClient: APIClient, sessionStore: SessionStore? = nil) {
        self.apiClient = apiClient
        self.sessionStore = sessionStore
    }

    // Sans session (aperçus SwiftUI), le Service se comporte comme pendant la visite.
    private var isGuest: Bool {
        get async { await sessionStore?.isGuest ?? true }
    }

    func fetchReminderSettings() async throws -> [ReminderSetting] {
        if await isGuest {
            return ReminderKind.allCases.map { ReminderSetting(kind: $0, isEnabled: false, time: .defaultTime) }
        }
        let response: [ReminderSettingResponse] = try await apiClient.request(path: "/appios/reminder-settings")
        let settings = response.compactMap(\.setting)
        // Ordre fixe de l'écran, celui de l'API.
        return ReminderKind.allCases.compactMap { kind in settings.first { $0.kind == kind } }
    }

    func updateReminderSetting(_ setting: ReminderSetting) async throws -> ReminderSetting {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = UpdateReminderSettingRequest(isEnabled: setting.isEnabled, sendTime: setting.time.apiText)
        let response: ReminderSettingResponse = try await apiClient.request(path: "/appios/reminder-settings/\(setting.kind.rawValue)", method: .patch, body: body)
        return response.setting ?? setting
    }
}
