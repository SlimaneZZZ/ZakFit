import Foundation
import Vapor

/// UC25, RG42 : au moins un champ ; un champ absent reste inchangé, null est refusé (champs non facultatifs)
struct UpdateReminderSettingDTO: Content {
    let isEnabled: Bool?
    let sendTime: String?

    enum CodingKeys: String, CodingKey {
        case isEnabled, sendTime
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        for key in c.allKeys where try c.decodeNil(forKey: key) {
            throw RemindersError.nullField(key.stringValue)
        }
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled)
        sendTime = try c.decodeIfPresent(String.self, forKey: .sendTime)
        guard isEnabled != nil || sendTime != nil else { throw RemindersError.emptyUpdate }
    }

    // Requête seulement : jamais encodé
    func encode(to encoder: any Encoder) throws {}
}
