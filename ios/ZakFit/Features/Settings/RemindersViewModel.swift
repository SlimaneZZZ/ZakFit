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

    // Heure affichée : celle du premier rappel (les quatre partagent l'heure dans cet écran).
    var time: ReminderTime { settings.first?.time ?? .defaultTime }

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
        let time = ReminderTime(hour: components.hour ?? 18, minute: components.minute ?? 0)
        guard time != self.time else { return }
        await save(settings.map { setting in
            var changed = setting
            changed.time = time
            return changed
        })
    }

    private func save(_ changes: [ReminderSetting]) async {
        guard savingKind == nil, !changes.isEmpty else { return }
        error = nil
        savingKind = changes.count == 1 ? changes[0].kind : changes[0].kind
        defer { savingKind = nil }
        let generation = session.generation
        var current = settings
        do {
            for change in changes {
                let saved = try await repository.updateReminderSetting(change)
                if let index = current.firstIndex(where: { $0.kind == saved.kind }) { current[index] = saved }
            }
            guard generation == session.generation else { return }
            state = .loaded(current)
            await scheduler.schedule(current)
            onChange(current)
        } catch let error as AppError {
            guard generation == session.generation else { return }
            if !session.handle(error, from: generation) { self.error = error }
        } catch {}
    }
}
