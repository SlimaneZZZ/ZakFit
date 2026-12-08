import Foundation

// Réglages des rappels (UC25, RG42) : un par type, toujours les quatre.
protocol ReminderSettingsRepository: Sendable {
    func fetchReminderSettings() async throws -> [ReminderSetting]
    func updateReminderSetting(_ setting: ReminderSetting) async throws -> ReminderSetting
}

struct APIReminderSettingsRepository: ReminderSettingsRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func fetchReminderSettings() async throws -> [ReminderSetting] {
        let response: [ReminderSettingResponse] = try await client.send(.reminderSettings())
        let settings = response.compactMap(\.setting)
        // Ordre fixe de l'écran, celui de l'API.
        return ReminderKind.allCases.compactMap { kind in settings.first { $0.kind == kind } }
    }

    func updateReminderSetting(_ setting: ReminderSetting) async throws -> ReminderSetting {
        let body = UpdateReminderSettingRequest(isEnabled: setting.isEnabled, sendTime: setting.time.apiText)
        let response: ReminderSettingResponse = try await client.send(.updateReminderSetting(kind: setting.kind, body))
        return response.setting ?? setting
    }
}
