protocol DayRepository: Sendable {
    // GET /appios/history/days/{date} : repas, total consommé et cible du jour (RG52) en un appel.
    // Jour futur : 400 → AppError.validation. L'écran ne le demande jamais.
    func day(_ date: LocalDate) async throws -> MealDay
}

struct APIDayRepository: DayRepository {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func day(_ date: LocalDate) async throws -> MealDay {
        let response: HistoryDayResponse = try await client.send(.historyDay(date))
        return response.day
    }
}
