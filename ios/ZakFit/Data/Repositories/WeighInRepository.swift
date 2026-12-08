import Foundation

// Pesées (UC22, RG39). 409 → .healthConsentRequired sans consentement actif.
protocol WeighInRepository: Sendable {
    // Du plus récent au plus ancien, 366 jours au plus.
    func fetchWeighIns(from: LocalDate, to: LocalDate) async throws -> [WeighIn]
    // `replaceExisting` confirme le remplacement de la pesée du jour (200) ; sans lui, 409 → .weighInDayTaken.
    func createWeighIn(day: LocalDate, weightKg: Decimal, healthUUID: UUID?, replaceExisting: Bool) async throws -> WeighIn
}

struct APIWeighInRepository: WeighInRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func fetchWeighIns(from: LocalDate, to: LocalDate) async throws -> [WeighIn] {
        let response: [WeighInResponse] = try await client.send(.weighIns(from: from, to: to))
        return response.map(\.weighIn).sorted { $0.weighedOn > $1.weighedOn }
    }

    func createWeighIn(day: LocalDate, weightKg: Decimal, healthUUID: UUID?, replaceExisting: Bool) async throws -> WeighIn {
        let body = CreateWeighInRequest(
            weighedOn: day,
            weightKg: weightKg,
            healthUUID: healthUUID?.uuidString.lowercased(),
            replaceExisting: replaceExisting
        )
        let response: WeighInResponse = try await client.send(.createWeighIn(body))
        return response.weighIn
    }
}
