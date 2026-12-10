import Foundation
import Observation

// Plage de la courbe des pesées (39:1016).
enum WeightRange: Int, CaseIterable, Identifiable {
    case month = 30
    case quarter = 90
    case year = 365

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .month: LocalizedStringResource("1 mois", comment: "Plage de la courbe des pesées.")
        case .quarter: LocalizedStringResource("3 mois", comment: "Plage de la courbe des pesées.")
        case .year: LocalizedStringResource("1 an", comment: "Plage de la courbe des pesées.")
        }
    }
}

// Écran Poids (39:1016) et saisie de la pesée du jour (RG39, interface HealthKitService).
@MainActor
@Observable
final class WeightViewModel: Identifiable {
    let id = UUID()
    var range: WeightRange = .month
    private(set) var state: LoadState<[WeighIn]> = .idle

    // Feuille de saisie.
    var entryText = ""
    private(set) var entryError: LocalizedStringResource?
    private(set) var isSaving = false
    private(set) var saveError: AppError?
    // Une pesée existe déjà aujourd'hui : la saisie demande de la remplacer (RG39).
    private(set) var needsReplaceConfirmation = false
    private(set) var savedWeighIn: WeighIn?
    private(set) var healthWriteFailed = false

    private let session: SessionStore
    private let service: WeighInService
    // Un seul enregistreur par écran : un nouvel essai réutilise la pesée déjà écrite dans Santé.
    private let recorder: WeighInRecorder

    init(session: SessionStore, service: WeighInService, healthKit: HealthKitService) {
        self.session = session
        self.service = service
        self.recorder = WeighInRecorder(service: service, healthService: healthKit)
    }
    private var timeZone: TimeZone { session.profileTimeZone }
    var today: LocalDate { LocalDate(Date(), in: timeZone) }

    var consentActive: Bool {
        session.user?.healthConsentActive ?? false
    }

    // Du plus récent au plus ancien.
    var weighIns: [WeighIn] { state.loadedValue ?? [] }
    var latest: WeighIn? { weighIns.first }

    // Écart entre la plus ancienne et la plus récente pesée de la plage.
    var change: Decimal? {
        guard let latest, let oldest = weighIns.last, oldest.id != latest.id else { return nil }
        return latest.weightKg - oldest.weightKg
    }

    var todayWeighIn: WeighIn? { weighIns.first { $0.weighedOn == today } }

    func load() async {
        guard consentActive else {
            state = .failed(.conflict(reason: .healthConsentRequired))
            return
        }
        if state.loadedValue == nil { state = .loading }
        let today = self.today
        do {
            let result = try await service.fetchWeighIns(
                from: today.adding(days: -(range.rawValue - 1)),
                to: today
            )
            state = .loaded(result.sorted { $0.weighedOn > $1.weighedOn })
        } catch let error as AppError {
            if !session.handle(error) { state = .failed(error) }
        } catch {}
    }

    // Ouverture de la saisie : le dernier poids sert d'exemple.
    func prepareEntry() {
        entryText = ""
        entryError = nil
        saveError = nil
        needsReplaceConfirmation = false
        savedWeighIn = nil
    }

    var entryPrompt: String {
        latest.map { WeightInput.text($0.weightKg) } ?? "70"
    }

    // « Enregistrer » : contrôle 30 à 300 kg, puis confirmation si la pesée du jour existe.
    func submitEntry() async {
        entryError = nil
        saveError = nil
        guard let kg = WeightInput.kilograms(from: entryText) else {
            entryError = LocalizedStringResource("Entre 30 et 300 kg.", comment: "Erreur : poids hors bornes (RG13).")
            return
        }
        if todayWeighIn != nil {
            needsReplaceConfirmation = true
            return
        }
        await save(kg: kg, replaceExisting: false)
    }

    func confirmReplace() async {
        needsReplaceConfirmation = false
        guard let kg = WeightInput.kilograms(from: entryText) else { return }
        await save(kg: kg, replaceExisting: true)
    }

    func cancelReplace() {
        needsReplaceConfirmation = false
    }

    private func save(kg: Decimal, replaceExisting: Bool) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let outcome = try await recorder.record(
                kg: kg,
                day: today,
                timeZone: timeZone,
                consentActive: consentActive,
                replaceExisting: replaceExisting
            )
            healthWriteFailed = outcome.healthWriteFailed
            savedWeighIn = outcome.weighIn
            await load()
        } catch AppError.conflict(reason: .weighInDayTaken) {
            // Pesée du jour arrivée entre-temps (import Santé, autre appareil) : on demande s'il faut la remplacer.
            needsReplaceConfirmation = true
        } catch let error as AppError {
            if !session.handle(error) { saveError = error }
        } catch {}
    }
}
