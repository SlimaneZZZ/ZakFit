import Foundation

// Pesées (UC22, RG39). 409 → .healthConsentRequired sans consentement actif.
// Pendant la visite : la pesée d'exemple, et toute écriture refusée.
struct WeighInService {
    private let apiClient: APIClient
    private let sessionStore: SessionStore?

    init(apiClient: APIClient, sessionStore: SessionStore? = nil) {
        self.apiClient = apiClient
        self.sessionStore = sessionStore
    }

    // Sans session (aperçus SwiftUI), le Service se comporte comme pendant la visite.
    private var isGuest: Bool {
        get async { await sessionStore?.isGuest ?? true }
    }

    // Du plus récent au plus ancien, 366 jours au plus.
    func fetchWeighIns(from: LocalDate, to: LocalDate) async throws -> [WeighIn] {
        if await isGuest {
            return SampleData.current.weighIns.filter { $0.weighedOn >= from && $0.weighedOn <= to }
        }
        let response: [WeighInResponse] = try await apiClient.request(
            path: "/appios/weigh-ins",
            query: [URLQueryItem(name: "from", value: from.description), URLQueryItem(name: "to", value: to.description)],
            conflictReason: .healthConsentRequired
        )
        return response.map(\.weighIn).sorted { $0.weighedOn > $1.weighedOn }
    }

    // `replaceExisting` confirme le remplacement de la pesée du jour (200) ; sans lui, 409 → .weighInDayTaken.
    func createWeighIn(day: LocalDate, weightKg: Decimal, healthUUID: UUID?, replaceExisting: Bool) async throws -> WeighIn {
        guard await !isGuest else { throw AppError.actionDenied }
        let body = CreateWeighInRequest(
            weighedOn: day,
            weightKg: weightKg,
            healthUUID: healthUUID?.uuidString.lowercased(),
            replaceExisting: replaceExisting
        )
        let response: WeighInResponse = try await apiClient.request(
            path: "/appios/weigh-ins",
            method: .post,
            body: body,
            // Avec `replaceExisting`, le jour pris n'est plus un conflit : seul le consentement manquant en reste un.
            conflictReason: replaceExisting ? .healthConsentRequired : .weighInDayTaken
        )
        return response.weighIn
    }
}
