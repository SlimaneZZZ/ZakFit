import Foundation

// Fuseau du profil (RG38, décision Q6) : à l'ouverture des onglets, si le fuseau de l'iPhone diffère de celui
// du profil, il est envoyé sans écran (PATCH /appios/profile/time-zone). Un échec est silencieux :
// on réessaiera à la prochaine ouverture des onglets.
enum TimeZoneSync {
    @MainActor
    static func run(session: SessionStore, service: ProfileService, deviceTimeZone: TimeZone = .current) async {
        guard session.isLoggedIn, let profile = session.user, profile.timeZone != deviceTimeZone.identifier else { return }
        do {
            let updated = try await service.updateTimeZone(deviceTimeZone.identifier)
            session.updateProfile(updated)
        } catch let error as AppError {
            session.handle(error)
        } catch {}
    }
}
