import Foundation
@testable import ZakFit

// Session ouverte et horloge arrêtée pour les tests des écrans Repas.
@MainActor
enum MealScreenSupport {
    static func instant(_ text: String) -> Date {
        try! Date(text, strategy: .iso8601)
    }

    static func profile(timeZone: String = "Europe/Paris") -> UserProfile {
        let sample = UserProfile.sample
        return UserProfile(
            id: sample.id,
            firstName: sample.firstName,
            lastName: sample.lastName,
            email: sample.email,
            role: sample.role,
            status: sample.status,
            timeZone: timeZone,
            healthConsentActive: true,
            calorieGoalDefined: true
        )
    }

    static func session(timeZone: String = "Europe/Paris") -> SessionStore {
        let tokenStore = InMemoryTokenStore(token: "jwt")
        return SessionStore(
            tokenStore: tokenStore,
            authRepository: FakeAuthRepository(tokenStore: tokenStore),
            profileRepository: FakeProfileRepository(),
            initialState: .signedIn(profile(timeZone: timeZone))
        )
    }
}
