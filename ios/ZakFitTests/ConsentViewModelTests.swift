import Foundation
import Testing
@testable import ZakFit

@MainActor
struct ConsentViewModelTests {
    private func makeViewModel(
        repository: FakeHealthConsentRepository = FakeHealthConsentRepository()
    ) -> (ConsentViewModel, SessionStore) {
        let tokenStore = InMemoryTokenStore(token: "jwt")
        let session = SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(),
            initialState: .needsConsent(.sample)
        )
        return (ConsentViewModel(repository: repository, session: session), session)
    }

    @Test func acceptingSendsTheCurrentTextVersionAndOpensTheTabs() async throws {
        let repository = FakeHealthConsentRepository()
        let (viewModel, session) = makeViewModel(repository: repository)

        await viewModel.accept()

        #expect(repository.grantCallCount == 1)
        let consent = try #require(try await repository.fetchConsents().first)
        #expect(consent.textVersion == "2026-11-v1")
        #expect(consent.isActive)
        guard case .signedIn(let profile) = session.state else {
            Issue.record("État attendu : signedIn, obtenu \(session.state)")
            return
        }
        #expect(profile.healthConsentActive)
        #expect(viewModel.error == nil)
    }

    @Test func alreadyActiveConsentIsTreatedAsAccepted() async {
        let existing = HealthConsent(id: UUID(), textVersion: "2026-11-v1", grantedAt: .now, withdrawnAt: nil)
        let (viewModel, session) = makeViewModel(repository: FakeHealthConsentRepository(consents: [existing]))

        await viewModel.accept()

        #expect(viewModel.error == nil)
        guard case .signedIn(let profile) = session.state else {
            Issue.record("État attendu : signedIn, obtenu \(session.state)")
            return
        }
        #expect(profile.healthConsentActive)
    }

    @Test func skippingSendsNothingAndOpensTheTabs() {
        let repository = FakeHealthConsentRepository()
        let (viewModel, session) = makeViewModel(repository: repository)

        viewModel.skip()

        #expect(repository.grantCallCount == 0)
        #expect(session.state == .signedIn(.sample))
    }

    @Test func networkErrorStaysOnTheScreen() async {
        let (viewModel, session) = makeViewModel(repository: FakeHealthConsentRepository(failure: .network))

        await viewModel.accept()

        #expect(viewModel.error == .network)
        #expect(session.state == .needsConsent(.sample))
    }

    @Test func expiredSessionReturnsToLogIn() async {
        let (viewModel, session) = makeViewModel(repository: FakeHealthConsentRepository(failure: .unauthorized))

        await viewModel.accept()

        #expect(session.state == .signedOut(.logIn(notice: .sessionExpired)))
        #expect(viewModel.error == nil)
    }

    // I2 : la réponse tardive du consentement de A ne touche pas la session de B,
    // ouverte entre-temps (B doit aussi passer par le consentement).
    @Test(arguments: [
        Result<HealthConsent, AppError>.failure(.unauthorized),
        .success(HealthConsent(id: UUID(), textVersion: "2026-11-v1", grantedAt: .now, withdrawnAt: nil)),
    ])
    func lateResponseOfPreviousSessionLeavesTheNewOneAlone(response: Result<HealthConsent, AppError>) async throws {
        let tokenStore = InMemoryTokenStore(token: "A")
        let session = SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(),
            initialState: .needsConsent(.sample)
        )
        let repository = GatedHealthConsentRepository()
        let viewModel = ConsentViewModel(repository: repository, session: session)
        let accept = Task { await viewModel.accept() }
        await letTaskStart()

        session.logOut()
        try tokenStore.saveToken("B")
        let userB = UserProfile(
            id: UUID(), firstName: "Bea", lastName: "Other", email: "bea@example.com",
            role: .user, status: .active, timeZone: "Europe/Paris",
            healthConsentActive: false, calorieGoalDefined: false
        )
        session.didLogIn(userB)
        repository.respond(response)
        await accept.value

        #expect(session.state == .needsConsent(userB))
        #expect(viewModel.error == nil)
    }
}
