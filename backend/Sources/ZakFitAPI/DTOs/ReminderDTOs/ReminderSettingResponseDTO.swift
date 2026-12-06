import Foundation
import Vapor

/// Un réglage de rappel (schéma ReminderSetting, RG42). `sendTime` est une heure locale « hh:mm ».
struct ReminderSettingResponseDTO: Content, Equatable {
    let id: UUID
    let kind: ReminderKind
    let isEnabled: Bool
    let sendTime: String
}
