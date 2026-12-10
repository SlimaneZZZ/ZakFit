import Foundation
import Observation

// Ce que contient le fichier : les repas, les séances ou les deux (valeurs attendues par l'API).
enum ExportContent: String, CaseIterable, Identifiable {
    case all
    case meals
    case activities

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .all: "Repas et séances"
        case .meals: "Repas"
        case .activities: "Séances"
        }
    }
}

// Export CSV d'une période (UC27, US25) : on choisit les dates et le contenu, l'API rend le fichier, on le partage.
@MainActor
@Observable
final class ExportViewModel: Identifiable {
    // L'API refuse une plage de 366 jours ou plus.
    static let maxDays = 366

    var from: Date
    var to: Date
    var content: ExportContent = .all
    private(set) var isLoading = false
    private(set) var appError: AppError?
    // Le fichier prêt à partager, dans le dossier temporaire de l'app.
    private(set) var fileURL: URL?

    private let service: HistoryService
    private let session: SessionStore

    init(service: HistoryService, session: SessionStore, from: LocalDate, to: LocalDate) {
        self.service = service
        self.session = session
        self.from = from.noon(in: session.profileTimeZone)
        self.to = to.noon(in: session.profileTimeZone)
    }

    var today: Date { LocalDate(Date(), in: session.profileTimeZone).noon(in: session.profileTimeZone) }

    private var fromDay: LocalDate { LocalDate(from, in: session.profileTimeZone) }
    private var toDay: LocalDate { LocalDate(to, in: session.profileTimeZone) }

    // Message à afficher sous les dates, ou nil si la période est bonne.
    var periodProblem: LocalizedStringResource? {
        if fromDay > toDay { return "La date de fin doit suivre la date de début." }
        if fromDay.days(to: toDay) >= Self.maxDays { return "La période compte 366 jours au plus." }
        return nil
    }

    var canExport: Bool { periodProblem == nil && !isLoading }

    // Une nouvelle période ou un autre contenu : l'ancien fichier ne correspond plus.
    func choiceChanged() {
        fileURL = nil
        appError = nil
    }

    func export() async {
        guard canExport else { return }
        isLoading = true
        defer { isLoading = false }
        appError = nil
        fileURL = nil
        let lang = Locale.current.language.languageCode?.identifier == "en" ? "en" : "fr"
        do {
            let data = try await service.exportCSV(from: fromDay, to: toDay, content: content, lang: lang)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("zakfit-\(fromDay)-\(toDay).csv")
            try data.write(to: url, options: .atomic)
            fileURL = url
        } catch let error as AppError {
            if !session.handle(error) { appError = error }
        } catch is CancellationError {
            // L'écran a été fermé pendant l'envoi : rien à afficher.
        } catch {
            appError = .server
        }
    }
}
