import Foundation
import Testing
@testable import ZakFit

// Relecture du lot C (C2) : un lot refusé par le serveur a un texte propre à l'import.
@MainActor
struct HealthImportErrorMessageTests {
    @Test(arguments: [AppError.server, AppError.validation(reason: "body too large")])
    func refusedBatchHasItsOwnText(error: AppError) throws {
        var message = try #require(HealthSettingsView.importErrorMessage(error))
        #expect(message.key == "L'import n'a pas abouti. Rien n'est perdu : réessaie.")
        message.locale = Locale(identifier: "en")
        #expect(String(localized: message) == "The import didn’t go through. Nothing is lost: try again.")
    }

    @Test(arguments: [AppError.network, AppError.conflict(reason: .healthConsentRequired), AppError.tooManyRequests])
    func otherErrorsKeepTheirMessage(error: AppError) {
        #expect(HealthSettingsView.importErrorMessage(error) == nil)
    }
}
