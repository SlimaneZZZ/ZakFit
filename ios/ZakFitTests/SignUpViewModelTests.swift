import Foundation
import Testing
@testable import ZakFit

@MainActor
struct SignUpViewModelTests {
    private func makeFilledViewModel(
        auth: FakeAuthRepository = FakeAuthRepository()
    ) -> SignUpViewModel {
        let viewModel = SignUpViewModel(authRepository: auth)
        viewModel.firstName = "Zak"
        viewModel.lastName = "LeBoss"
        viewModel.email = "  zak.leboss@example.com "
        viewModel.password = "ZakFit2026"
        viewModel.passwordConfirmation = "ZakFit2026"
        viewModel.isAdult = true
        return viewModel
    }

    @Test func successfulSignUpReturnsTheTrimmedEmailAndCreatesNoToken() async throws {
        let tokenStore = InMemoryTokenStore()
        let auth = FakeAuthRepository(tokenStore: tokenStore)
        let viewModel = makeFilledViewModel(auth: auth)

        let email = await viewModel.submit()

        #expect(email == "zak.leboss@example.com")
        #expect(auth.registerCallCount == 1)
        #expect(auth.lastEmail == "zak.leboss@example.com")
        #expect(try tokenStore.readToken() == nil)
        #expect(viewModel.submitError == nil)
    }

    @Test func takenEmailShowsTheErrorUnderTheEmailField() async {
        let auth = FakeAuthRepository(registerResult: .failure(.conflict(reason: .emailTaken)))
        let viewModel = makeFilledViewModel(auth: auth)

        let email = await viewModel.submit()

        #expect(email == nil)
        #expect(viewModel.error(for: .email) == .emailTaken)
        #expect(!viewModel.canSubmit)

        // Corriger l'email efface l'erreur et réactive le bouton.
        viewModel.email = "zak.autre@example.com"
        #expect(viewModel.error(for: .email) == nil)
        #expect(viewModel.canSubmit)
    }

    @Test func invalidEmailIsCaughtLocallyAndNothingIsSent() async {
        let auth = FakeAuthRepository()
        let viewModel = makeFilledViewModel(auth: auth)
        viewModel.email = "zak@exemple"

        viewModel.fieldDidLoseFocus(.email)
        #expect(viewModel.error(for: .email) == .invalidEmail)
        #expect(!viewModel.canSubmit)

        let email = await viewModel.submit()
        #expect(email == nil)
        #expect(auth.registerCallCount == 0)
    }

    @Test func submittingAnEmptyFormShowsEveryErrorAndSendsNothing() async {
        let auth = FakeAuthRepository()
        let viewModel = SignUpViewModel(authRepository: auth)
        viewModel.isAdult = true

        let email = await viewModel.submit()

        #expect(email == nil)
        #expect(auth.registerCallCount == 0)
        #expect(viewModel.error(for: .firstName) == .firstNameMissing)
        #expect(viewModel.error(for: .lastName) == .lastNameMissing)
        #expect(viewModel.error(for: .email) == .invalidEmail)
        #expect(viewModel.error(for: .password) == .passwordTooShort)
        #expect(viewModel.error(for: .passwordConfirmation) == .confirmationMissing)
    }

    @Test func uncheckedAgeBoxDisablesTheButtonAndSendsNothing() async {
        let auth = FakeAuthRepository()
        let viewModel = makeFilledViewModel(auth: auth)
        viewModel.isAdult = false

        #expect(!viewModel.canSubmit)
        let email = await viewModel.submit()
        #expect(email == nil)
        #expect(auth.registerCallCount == 0)
    }

    @Test func passingThroughAnEmptyFieldShowsNoError() {
        let viewModel = SignUpViewModel(authRepository: FakeAuthRepository())
        viewModel.fieldDidLoseFocus(.firstName)
        #expect(viewModel.error(for: .firstName) == nil)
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

    @Test(arguments: [AppError.network, .tooManyRequests, .server])
    func otherErrorsShowABanner(error: AppError) async {
        let auth = FakeAuthRepository(registerResult: .failure(error))
        let viewModel = makeFilledViewModel(auth: auth)
        let email = await viewModel.submit()
        #expect(email == nil)
        #expect(viewModel.submitError == error)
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
