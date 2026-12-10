import Foundation
import Testing
@testable import ZakFit

@MainActor
struct SignUpViewModelTests {
    // Inscription en visite : la validation se vérifie sans rien envoyer.
    private func makeFilledViewModel() -> SignUpViewModel {
        let viewModel = SignUpViewModel(session: .preview())
        viewModel.firstName = "Zak"
        viewModel.lastName = "LeBoss"
        viewModel.email = "  zak.leboss@example.com "
        viewModel.password = "ZakFit2026"
        viewModel.passwordConfirmation = "ZakFit2026"
        viewModel.isAdult = true
        return viewModel
    }

    @Test func mismatchedConfirmationClearsWhenThePasswordIsFixed() {
        let viewModel = makeFilledViewModel()
        viewModel.passwordConfirmation = "ZakFit2027"
        viewModel.fieldDidLoseFocus(.passwordConfirmation)
        #expect(viewModel.error(for: .passwordConfirmation) == .passwordMismatch)

        viewModel.password = "ZakFit2027"
        #expect(viewModel.error(for: .passwordConfirmation) == nil)
    }

    @Test(arguments: [
        ("court1", SignUpFieldError.passwordTooShort),
        ("12345678", .passwordMissingLetter),
        ("motdepasse", .passwordMissingDigit),
        (String(repeating: "é", count: 36) + "1", .passwordTooLong),
    ])
    func passwordRules(password: String, expected: SignUpFieldError) {
        #expect(SignUpRules.passwordError(password) == expected)
    }

    @Test(arguments: ["zak@exemple", "zak", "@example.com", "zak@@example.com", "zak@example..com", "zak @example.com"])
    func invalidEmails(email: String) {
        #expect(SignUpRules.emailError(email) == .invalidEmail)
    }

    @Test(arguments: ["zak@example.com", "Zak.LeBoss+test@sub.example.fr", " zak@example.com "])
    func validEmails(email: String) {
        #expect(SignUpRules.emailError(email) == nil)
    }

    @Test func namesFollowTheAPILimits() {
        #expect(SignUpRules.nameError("   ", missing: .firstNameMissing) == .firstNameMissing)
        #expect(SignUpRules.nameError(String(repeating: "a", count: 50), missing: .lastNameMissing) == nil)
        #expect(SignUpRules.nameError(String(repeating: "a", count: 51), missing: .lastNameMissing) == .nameTooLong)
    }

    @Test func everyFieldMessageExistsInFrenchAndEnglish() throws {
        let errors: [SignUpFieldError] = [
            .firstNameMissing, .lastNameMissing, .nameTooLong, .invalidEmail, .emailTaken,
            .passwordTooShort, .passwordMissingLetter, .passwordMissingDigit, .passwordTooLong,
            .confirmationMissing, .passwordMismatch,
        ]
        for error in errors {
            var french = error.message
            french.locale = Locale(identifier: "fr")
            var english = error.message
            english.locale = Locale(identifier: "en")
            let frenchText = String(localized: french)
            let englishText = String(localized: english)
            #expect(!frenchText.isEmpty)
            #expect(frenchText != englishText, "Pas de traduction anglaise pour \(frenchText)")
        }
    }
}
