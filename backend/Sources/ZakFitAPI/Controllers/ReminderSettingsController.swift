import Fluent
import Foundation
import Vapor

/// /appios/reminder-settings : réglages des rappels et messages, programmés en local par l'app (UC25, RG42)
struct ReminderSettingsController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let settings = routes.grouped("reminder-settings")
        settings.get(use: index)
        settings.patch(":kind", use: update)
    }

    // MARK: - Fonctions appios seules

    /// UC25, US23, RG42. Un réglage par type, toujours les quatre.
    @Sendable
    func index(req: Request) async throws -> [ReminderSettingResponseDTO] {
        let user = try req.auth.require(User.self)
        return try await ReminderService.list(user: user, on: req.db)
    }

    /// UC25, US23, RG42. Type inconnu, corps vide ou heure mal formée : 400.
    @Sendable
    func update(req: Request) async throws -> ReminderSettingResponseDTO {
        let user = try req.auth.require(User.self)
        guard let raw = req.parameters.get("kind"), let kind = ReminderKind(rawValue: raw) else {
            throw RemindersError.invalidKind
        }
        let dto = try req.content.decode(UpdateReminderSettingDTO.self)
        return try await ReminderService.update(kind: kind, dto, user: user, on: req.db)
    }
}
