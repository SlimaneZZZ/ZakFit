import Foundation

// Fuseau du profil (RG38, décision Q6) : au lancement, si le fuseau de l'iPhone diffère de celui du profil,
// il est envoyé sans écran (PATCH /appios/profile/time-zone). Un échec est silencieux : on réessaiera à la session suivante.
// Un même fuseau n'est tenté qu'une fois par session ouverte : MainTabView peut réapparaître (fin du questionnaire)
// pendant un envoi, et un refus durable de l'API (400) ne repart pas à chaque fois (relecture du lot B, T1).
enum TimeZoneSync {
    // Essai déjà fait : la session (référence faible, pour ne jamais la confondre avec une autre), sa génération et le fuseau.
    // Un par SessionStore : l'app n'en a qu'un, les tests en créent plusieurs en parallèle.
    private struct Attempt {
        weak var session: SessionStore?
        let generation: SessionGeneration
        let identifier: String
    }

    @MainActor private static var attempts: [Attempt] = []

    @MainActor
    static func run(environment: AppEnvironment, deviceTimeZone: TimeZone = .current) async {
        let session = environment.session
        guard case .signedIn(let profile) = session.state, profile.timeZone != deviceTimeZone.identifier else { return }
        let generation = session.generation
        let identifier = deviceTimeZone.identifier
        attempts.removeAll { $0.session == nil }
        if attempts.contains(where: { $0.session === session && $0.generation == generation && $0.identifier == identifier }) {
            return
        }
        attempts.removeAll { $0.session === session }
        attempts.append(Attempt(session: session, generation: generation, identifier: identifier))
        do {
            let updated = try await environment.profileRepository.updateTimeZone(deviceTimeZone.identifier)
            session.updateProfile(updated, from: generation)
        } catch let error as AppError {
            session.handle(error, from: generation)
        } catch {}
    }
}
