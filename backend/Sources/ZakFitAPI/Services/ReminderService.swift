import Fluent
import Foundation
import SQLKit

/// Réglages des rappels et messages (RG42). Créés à l'inscription, un par type ; un réglage absent est recréé
/// à la volée, activé à 18:00 (hypothèse H21 de la recherche du 04/12 : le contrat n'a pas de 404).
/// La colonne `send_time` est un TIME : lue avec TIME_FORMAT, écrite en « hh:mm:00 ».
enum ReminderService {
    /// Heure locale hh:mm, de 00:00 à 23:59 (motif du contrat)
    static func isValidTime(_ text: String) -> Bool {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard text.count == 5, parts.count == 2, parts.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let hour = Int(parts[0]), let minute = Int(parts[1]) else { return false }
        return (0...23).contains(hour) && (0...59).contains(minute)
    }

    /// UC25 : les quatre réglages, dans l'ordre de la colonne ENUM
    static func list(user: User, on database: any Database) async throws -> [ReminderSettingResponseDTO] {
        let userID = try user.requireID()
        try await createMissing(userID: userID, on: database)
        return try await (database as! any SQLDatabase).raw("""
            SELECT \(columns) FROM reminder_setting WHERE id_user = \(bind: userID) ORDER BY kind
            """).all().map(response)
    }

    /// UC25, US23 : active ou désactive un type, ou change son heure ; un champ absent reste inchangé
    static func update(kind: ReminderKind, _ dto: UpdateReminderSettingDTO, user: User,
                       on database: any Database) async throws -> ReminderSettingResponseDTO {
        if let time = dto.sendTime, !isValidTime(time) { throw RemindersError.invalidSendTime }
        let userID = try user.requireID()
        try await createMissing(userID: userID, on: database)
        let sql = database as! any SQLDatabase
        let time = dto.sendTime.map { $0 + ":00" }
        try await sql.raw("""
            UPDATE reminder_setting
            SET is_enabled = COALESCE(\(bind: dto.isEnabled), is_enabled), send_time = COALESCE(\(bind: time), send_time)
            WHERE id_user = \(bind: userID) AND kind = \(bind: kind.rawValue)
            """).run()
        guard let row = try await sql.raw("""
            SELECT \(columns) FROM reminder_setting WHERE id_user = \(bind: userID) AND kind = \(bind: kind.rawValue)
            """).first() else { throw RemindersError.invalidKind }
        return try response(row)
    }

    // MARK: - Outils

    /// Recrée les réglages manquants avec les valeurs par défaut de la base (activé, 18:00).
    /// Une création simultanée du même réglage est départagée par `uq_reminder_setting`.
    private static func createMissing(userID: UUID, on database: any Database) async throws {
        let sql = database as! any SQLDatabase
        let present = Set(try await sql.raw("SELECT kind FROM reminder_setting WHERE id_user = \(bind: userID)")
            .all().map { try $0.decode(column: "kind", as: ReminderKind.self) })
        for kind in ReminderKind.allCases where !present.contains(kind) {
            do {
                try await sql.raw("""
                    INSERT INTO reminder_setting (id_reminder_setting, kind, id_user)
                    VALUES (\(bind: UUID()), \(bind: kind.rawValue), \(bind: userID))
                    """).run()
            } catch where String(reflecting: error).contains("uq_reminder_setting") {
                continue
            }
        }
    }

    private static let columns: SQLQueryString = """
        id_reminder_setting, kind, is_enabled, TIME_FORMAT(send_time, '%H:%i') AS send_time
        """

    private static func response(_ row: any SQLRow) throws -> ReminderSettingResponseDTO {
        ReminderSettingResponseDTO(
            id: try row.decode(column: "id_reminder_setting", as: UUID.self),
            kind: try row.decode(column: "kind", as: ReminderKind.self),
            isEnabled: try row.decode(column: "is_enabled", as: Bool.self),
            sendTime: try row.decode(column: "send_time", as: String.self))
    }
}
