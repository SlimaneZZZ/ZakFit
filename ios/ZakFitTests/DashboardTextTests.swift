import Foundation
import Testing
@testable import ZakFit

// Textes des 5 codes (RG49), en français et en anglais, avec les arrondis de l'API.
struct DashboardTextTests {
    private func resolve(_ resource: LocalizedStringResource, in language: String) -> String {
        var resource = resource
        resource.locale = Locale(identifier: language)
        return String(localized: resource)
    }

    @Test func calorieGoalExceeded() {
        let text = DashboardText.alert(.calorieGoalExceeded(percent: Decimal(string: "104.4")!, excessKcal: Decimal(string: "116.00")!))
        #expect(resolve(text, in: "fr") == "Objectif calorique dépassé de 116 kcal")
        #expect(resolve(text, in: "en") == "Calorie goal exceeded by 116 kcal")
    }

    @Test func macroHigh() {
        let text = DashboardText.alert(.macroHigh(.fat, percent: Decimal(string: "115.6")!))
        #expect(resolve(text, in: "fr") == "Lipides : 116 % de ton objectif")
        #expect(resolve(text, in: "en") == "Fat: 116% of your goal")
    }

    @Test func macroLow() {
        let text = DashboardText.alert(.macroLow(.protein, percent: Decimal(string: "63.4")!))
        #expect(resolve(text, in: "fr") == "Protéines : seulement 63 % de ton objectif")
        #expect(resolve(text, in: "en") == "Protein: only 63% of your goal")
    }

    @Test(arguments: [
        (Macro.protein, "Il te manque 36 g de protéines", "You're 36 g short on protein"),
        (Macro.carbs, "Il te manque 36 g de glucides", "You're 36 g short on carbs"),
        (Macro.fat, "Il te manque 36 g de lipides", "You're 36 g short on fat"),
    ])
    func macroMissing(macro: Macro, french: String, english: String) {
        let text = DashboardText.missing(macro, grams: Decimal(string: "36.23")!)
        #expect(resolve(text, in: "fr") == french)
        #expect(resolve(text, in: "en") == english)
    }

    @Test func activitySuggestion() {
        let withKcal = DashboardText.activitySuggestion(minutes: 75, activityName: "Course à pied", kcal: Decimal(string: "726.25")!)
        #expect(resolve(withKcal, in: "fr") == "75 min de course à pied pour atteindre ton objectif · 726 kcal")
        let withoutKcal = DashboardText.activitySuggestion(minutes: 55, activityName: "Marche rapide", kcal: nil)
        #expect(resolve(withoutKcal, in: "fr") == "55 min de marche rapide pour atteindre ton objectif")
        // En anglais, l'écran passe le nom anglais du référentiel (relecture m4).
        let english = DashboardText.activitySuggestion(minutes: 75, activityName: "Running", kcal: Decimal(string: "726.25")!)
        #expect(resolve(english, in: "en") == "75 min of running to reach your goal · 726 kcal")
    }

    // Relecture M1 : élision devant une voyelle, accentuée ou non.
    @Test func vowelNamesAreElided() {
        let elliptical = DashboardText.activitySuggestion(minutes: 45, activityName: "Elliptique", kcal: nil)
        #expect(resolve(elliptical, in: "fr") == "45 min d'elliptique pour atteindre ton objectif")
        #expect(resolve(elliptical, in: "en") == "45 min of elliptique to reach your goal")
        let withKcal = DashboardText.activitySuggestion(minutes: 30, activityName: "Équitation", kcal: Decimal(120))
        #expect(resolve(withKcal, in: "fr") == "30 min d'équitation pour atteindre ton objectif · 120 kcal")
        #expect(!DashboardText.elides("Natation"))
    }

    @Test func halfIsRoundedAwayFromZeroLikeTheAPI() {
        #expect(DashboardFormat.percent(Decimal(string: "23.5")!) == 24)
        #expect(DashboardFormat.whole(Decimal(string: "82.5")!) == "83")
    }

    @Test func acronymsKeepTheirCapitals() {
        #expect(DashboardText.lowercasedStart("VTT tout-terrain") == "VTT tout-terrain")
        #expect(DashboardText.lowercasedStart("Natation") == "natation")
    }
}

// Groupement des milliers gardé dans les phrases composées (« 1 134 kcal » en français).
struct DashboardTextGroupingTests {
    @Test func thousandsKeepTheirSeparator() {
        let expected = DashboardFormat.whole(1134)
        let text = DashboardText.activitySuggestion(minutes: 105, activityName: "Course lente", kcal: 1134)
        #expect(String(localized: text).hasSuffix("· \(expected) kcal"))
        #expect(expected.count == 5)
    }

    // Même chemin que l'écran : JSON de l'API décodé, puis résolution sans locale imposée.
    @Test @MainActor func decodedSuggestionKeepsSeparator() async throws {
        let json = DashboardFixtures.morning.replacingOccurrences(of: "\"kcal\":726.25", with: "\"kcal\":1134")
        let repository = StubbedGroupingRepository(json: json)
        let dashboard = try await repository.dashboard(on: nil)
        let kcal = try #require(dashboard.recommendations.compactMap { recommendation -> Decimal? in
            if case .activitySuggestion(_, _, _, let kcal) = recommendation { return kcal } else { return nil }
        }.first)
        let text = String(localized: DashboardText.activitySuggestion(minutes: 105, activityName: "Course lente", kcal: kcal))
        #expect(text.hasSuffix("· \(DashboardFormat.whole(1134)) kcal"))
        #expect(DashboardFormat.whole(kcal).count == 5)
    }
}

private struct StubbedGroupingRepository: DashboardRepository {
    let api: StubAPI
    private let repository: APIDashboardRepository

    init(json: String) {
        api = StubAPI(status: 200, json: json)
        repository = APIDashboardRepository(client: api.client(tokenStore: InMemoryTokenStore(token: "jwt")))
    }

    func dashboard(on date: LocalDate?) async throws -> Dashboard {
        try await repository.dashboard(on: date)
    }
}
