import Foundation
import Testing
@testable import ZakFit

// Export CSV (UC27, US25) : la période est vérifiée avant l'envoi, et le fichier reçu est écrit pour le partage.
@MainActor
struct ExportViewModelTests {
    private func viewModel(_ api: StubAPI, from: String, to: String) -> ExportViewModel {
        let session = api.session()
        let service = HistoryService(apiClient: api.client(keychain: StubAPI.keychain(token: "jwt")), sessionStore: session)
        return ExportViewModel(service: service, session: session, from: LocalDate(from)!, to: LocalDate(to)!)
    }

    @Test func aGoodPeriodHasNoProblem() {
        let model = viewModel(StubAPI(status: 200, json: ""), from: "2026-11-01", to: "2026-11-30")
        #expect(model.periodProblem == nil)
        #expect(model.canExport)
    }

    @Test func anEndBeforeTheStartIsRefused() {
        let model = viewModel(StubAPI(status: 200, json: ""), from: "2026-11-30", to: "2026-11-01")
        #expect(model.periodProblem != nil)
        #expect(!model.canExport)
    }

    @Test func aPeriodOf366DaysIsRefusedLikeTheAPI() {
        // Du 01/01 au 31/12/2026 : 364 jours d'écart, accepté. Jusqu'au 01/01/2027 : 365, accepté. 02/01/2027 : 366, refusé.
        let api = StubAPI(status: 200, json: "")
        #expect(viewModel(api, from: "2026-01-01", to: "2027-01-01").periodProblem == nil)
        #expect(viewModel(api, from: "2026-01-01", to: "2027-01-02").periodProblem != nil)
    }

    @Test func exportSendsTheChoicesAndWritesTheFile() async throws {
        let csv = "date;type\r\n2026-11-02;repas\r\n"
        let api = StubAPI(status: 200, json: csv)
        let model = viewModel(api, from: "2026-11-02", to: "2026-11-08")
        model.content = .meals

        await model.export()

        let request = try #require(api.requests.first)
        let query = URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(request.url?.path() == "/appios/export")
        #expect(query.first { $0.name == "from" }?.value == "2026-11-02")
        #expect(query.first { $0.name == "to" }?.value == "2026-11-08")
        #expect(query.first { $0.name == "content" }?.value == "meals")
        let url = try #require(model.fileURL)
        #expect(url.lastPathComponent == "zakfit-2026-11-02-2026-11-08.csv")
        #expect(try String(contentsOf: url, encoding: .utf8) == csv)
        #expect(model.appError == nil)

        // Un autre choix rend le fichier caduc.
        model.content = .all
        model.choiceChanged()
        #expect(model.fileURL == nil)
    }
}
