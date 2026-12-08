import Foundation

// Fuseau du profil (RG38, décision Q6) : au lancement, si le fuseau de l'iPhone diffère de celui du profil,
// il est envoyé sans écran (PATCH /appios/profile/time-zone). Un échec est silencieux : on réessaiera au lancement suivant.
enum TimeZoneSync {
    @MainActor
    static func run(environment: AppEnvironment, deviceTimeZone: TimeZone = .current) async {
        let session = environment.session
        guard case .signedIn(let profile) = session.state, profile.timeZone != deviceTimeZone.identifier else { return }
        let generation = session.generation
        do {
            let updated = try await environment.profileRepository.updateTimeZone(deviceTimeZone.identifier)
            session.updateProfile(updated, from: generation)
        } catch let error as AppError {
            session.handle(error, from: generation)
        } catch {}
    }
}
