import Foundation
import Observation

// Rappels (39:1233, RG42, décision Q3) : les 4 types de l'API, une heure commune, 18 h 00 par défaut.
// Chaque changement est envoyé à l'API, puis les notifications locales sont reprogrammées.
@MainActor
@Observable
final class RemindersViewModel {
    private(set) var state: LoadState<[ReminderSetting]> = .idle
    private(set) var error: AppError?
    private(set) var savingKind: ReminderKind?
    // Notifications refusées dans iOS : les rappels activés ne s'afficheront pas (relecture du lot B, N1).
    private(set) var notificationsDenied = false

    @ObservationIgnored private let repository: any ReminderSettingsRepository
    @ObservationIgnored private let scheduler: any NotificationScheduler
    @ObservationIgnored private let session: SessionStore
    @ObservationIgnored private let onChange: @MainActor ([ReminderSetting]) -> Void

    init(
        repository: any ReminderSettingsRepository,
        scheduler: any NotificationScheduler,
        session: SessionStore,
        onChange: @escaping @MainActor ([ReminderSetting]) -> Void = { _ in }
    ) {
        self.repository = repository
        self.scheduler = scheduler
        self.session = session
        self.onChange = onChange
    }

    var settings: [ReminderSetting] { state.loadedValue ?? [] }

    // Heure demandée dont le changement n'a réussi que pour une partie des rappels (relecture R2, M1).
    private(set) var requestedTime: ReminderTime?

    // Échec partiel : une partie des rappels est à l'heure demandée, l'autre est restée à l'ancienne.
    // L'écran le dit et propose « Réessayer », qui n'envoie que les rappels restants.
    var hasPendingTimeChange: Bool {
        guard let requestedTime else { return false }
        return settings.contains { $0.time == requestedTime } && settings.contains { $0.time != requestedTime }
    }

    // Heure affichée : celle du premier rappel (les quatre partagent l'heure dans cet écran),
    // ou l'heure demandée tant qu'un changement est resté en partie.
    var time: ReminderTime {
        if hasPendingTimeChange, let requestedTime { return requestedTime }
        return settings.first?.time ?? .defaultTime
    }

    var timeAsDate: Date {
        var calendar = Calendar.current
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: time.hour, minute: time.minute)) ?? .now
    }

    func load() async {
        if state.loadedValue == nil { state = .loading }
        let generation = session.generation
        do {
            let settings = try await repository.fetchReminderSettings()
            guard generation == session.generation else { return }
            state = .loaded(settings)
            await scheduler.schedule(settings)
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) { state = .failed(error) }
        } catch {}
    }

    // Interrupteur d'un rappel. Désactivé, sa notification n'est plus programmée.
    func setEnabled(_ isEnabled: Bool, for kind: ReminderKind) async {
        guard var setting = settings.first(where: { $0.kind == kind }), setting.isEnabled != isEnabled else { return }
        // L'autorisation n'était demandée qu'au questionnaire : sans accord santé ou après « Plus tard »,
        // un rappel activé ici ne s'affichait jamais. iOS ne montre sa demande qu'une fois.
        if isEnabled { notificationsDenied = !(await scheduler.requestAuthorization()) }
        setting.isEnabled = isEnabled
        await save([setting])
    }

    // Heure commune des rappels.
    func setTime(_ date: Date) async {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        await changeTime(to: ReminderTime(hour: components.hour ?? 18, minute: components.minute ?? 0))
    }

    // « Réessayer » après un échec partiel : seuls les rappels restés à l'ancienne heure repartent.
    func retryTimeChange() async {
        guard hasPendingTimeChange, let requestedTime else { return }
        await changeTime(to: requestedTime)
    }

    // Seuls les rappels pas encore à cette heure partent : après un échec partiel,
    // choisir à nouveau la même heure envoie ceux qui restent.
    private func changeTime(to time: ReminderTime) async {
        guard savingKind == nil, settings.contains(where: { $0.time != time }) else { return }
        requestedTime = time
        await save(settings.filter { $0.time != time }.map { setting in
            var changed = setting
            changed.time = time
            return changed
        })
        if !hasPendingTimeChange { requestedTime = nil }
    }

    // Heure dans la langue et le réglage 12/24 h de l'iPhone : « 18:00 », « 6:00 PM » (relecture du lot B).
    nonisolated static func displayText(_ time: ReminderTime, locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let components = DateComponents(year: 2026, month: 1, day: 1, hour: time.hour, minute: time.minute)
        guard let date = calendar.date(from: components) else { return time.apiText }
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: .gmt))
    }

    private func save(_ changes: [ReminderSetting]) async {
        guard savingKind == nil, !changes.isEmpty else { return }
        error = nil
        savingKind = changes.count == 1 ? changes[0].kind : changes[0].kind
        defer { savingKind = nil }
        let generation = session.generation
        var current = settings
        var failure: (any Error)?
        for change in changes {
            do {
                let saved = try await repository.updateReminderSetting(change)
                if let index = current.firstIndex(where: { $0.kind == saved.kind }) { current[index] = saved }
            } catch {
                failure = error
                break
            }
        }
        guard generation == session.generation else { return }
        if let error = failure as? AppError, session.handle(error, from: generation) { return }
        // Même après un échec, les PATCH déjà acceptés sont enregistrés côté serveur : l'écran,
        // les notifications et l'onglet Objectifs suivent ce qui a réussi (relecture du lot B, R2).
        state = .loaded(current)
        await scheduler.schedule(current)
        onChange(current)
        if let failure { error = failure as? AppError }
    }
}
