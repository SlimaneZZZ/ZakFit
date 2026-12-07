import Foundation
import Testing
@testable import ZakFit

struct AppErrorTests {
    private func resolve(_ resource: LocalizedStringResource, in language: String) -> String {
        var resource = resource
        resource.locale = Locale(identifier: language)
        return String(localized: resource)
    }

    @Test(arguments: [
        AppError.network, .unauthorized, .invalidCredentials, .forbidden(reason: nil), .actionDenied, .notFound,
        .conflict(reason: .emailTaken), .conflict(reason: .healthConsentAlreadyActive), .conflict(reason: .other),
        .validation(reason: "L'email n'a pas un format valide."), .tooManyRequests, .server, .secureStorage,
    ])
    func messageExistsInFrenchAndEnglish(error: AppError) {
        let french = resolve(error.message, in: "fr")
        let english = resolve(error.message, in: "en")
        #expect(!french.isEmpty)
        #expect(!english.isEmpty)
        #expect(french != english)
    }

    @Test func invalidCredentialsUsesRG04Text() {
        #expect(resolve(AppError.invalidCredentials.message, in: "fr") == "Email ou mot de passe incorrect")
        #expect(resolve(AppError.conflict(reason: .emailTaken).message, in: "fr") == "Cet email est déjà utilisé")
    }

    // Décision 4 : seul le 403 affiche le texte de l'API, qui porte la date du blocage.
    @Test func forbiddenShowsApiReasonAsIs() {
        let reason = "Ton compte est bloqué jusqu'au 15/12/2026."
        #expect(resolve(AppError.forbidden(reason: reason).message, in: "fr") == reason)
        #expect(resolve(AppError.forbidden(reason: reason).message, in: "en") == reason)
    }

    @Test func validationNeverShowsApiReason() {
        let reason = "L'email n'a pas un format valide."
        #expect(resolve(AppError.validation(reason: reason).message, in: "fr") != reason)
    }
}
