import Foundation
import Testing
@testable import ZakFit

@MainActor
struct LogInViewModelTests {
    private func makeViewModel(
        logInResult: Result<UserProfile, AppError> = .success(.sample),
        notice: SessionNotice? = nil
    ) -> (LogInViewModel, SessionStore, InMemoryTokenStore, FakeAuthRepository) {
        let tokenStore = InMemoryTokenStore()
        let auth = FakeAuthRepository(logInResult: logInResult, tokenStore: tokenStore)
        let session = SessionStore(
            tokenStore: tokenStore,
            authRepository: auth,
            profileRepository: FakeProfileRepository(),
            initialState: .signedOut(.logIn(notice: notice))
        )
        let viewModel = LogInViewModel(
            authRepository: auth,
            session: session,
            prefilledEmail: "zak.leboss@example.com",
            notice: notice
        )
        viewModel.password = "ZakFit2026"
        return (viewModel, session, tokenStore, auth)
    }

    @Test func successfulLogInSavesTheTokenAndOpensTheSession() async throws {
        let (viewModel, session, tokenStore, auth) = makeViewModel()

        await viewModel.submit()

        #expect(auth.logInCallCount == 1)
        #expect(try tokenStore.readToken() == FakeAuthRepository.fakeToken)
        #expect(session.state == .needsConsent(.sample))
        #expect(viewModel.banner == nil)
    }

    @Test func wrongPasswordShowsRG04AndCreatesNoToken() async throws {
        let (viewModel, session, tokenStore, _) = makeViewModel(logInResult: .failure(.invalidCredentials))

        await viewModel.submit()

        #expect(viewModel.banner == .invalidCredentials)
        #expect(try tokenStore.readToken() == nil)
        #expect(session.state == .signedOut(.logIn(notice: nil)))
        // Comme la maquette : l'email reste, le mot de passe est effacé.
        #expect(viewModel.email == "zak.leboss@example.com")
        #expect(viewModel.password.isEmpty)
    }

    @Test func rg04MessageHasNoFinalPeriod() {
        var french = AppError.invalidCredentials.message
        french.locale = Locale(identifier: "fr")
        #expect(String(localized: french) == "Email ou mot de passe incorrect")
    }

    @Test func blockedAccountShowsTheReasonOfTheAPI() async throws {
        let reason = "Ton compte est bloqué jusqu'au 15/12/2026."
        let (viewModel, session, tokenStore, _) = makeViewModel(logInResult: .failure(.forbidden(reason: reason)))

        await viewModel.submit()

        #expect(viewModel.banner == .forbidden(reason: reason))
        #expect(try tokenStore.readToken() == nil)
        #expect(session.state == .signedOut(.logIn(notice: nil)))
        #expect(viewModel.password == "ZakFit2026")
    }

    @Test(arguments: [AppError.tooManyRequests, .network, .server])
    func otherErrorsShowTheirMessage(error: AppError) async {
        let (viewModel, _, _, _) = makeViewModel(logInResult: .failure(error))
        await viewModel.submit()
        #expect(viewModel.banner == error)
    }

    @Test func sessionNoticeIsShownOnArrival() {
        let (expired, _, _, _) = makeViewModel(notice: .sessionExpired)
        #expect(expired.banner == .unauthorized)

        let (suspended, _, _, _) = makeViewModel(notice: .accountRestricted(reason: "Ton compte est suspendu."))
        #expect(suspended.banner == .forbidden(reason: "Ton compte est suspendu."))
    }

    @Test func emptyFieldsDisableTheButtonAndSendNothing() async {
        let (viewModel, _, _, auth) = makeViewModel()
        viewModel.password = ""
        #expect(!viewModel.canSubmit)
        await viewModel.submit()
        #expect(auth.logInCallCount == 0)
    }
}
