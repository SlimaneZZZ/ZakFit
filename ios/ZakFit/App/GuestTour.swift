import Foundation
import Observation

// Visite sans compte en cours (cas « Découvrir l'app »). Créée par RootView à l'entrée dans `SessionState.guestTour`,
// jetée à la sortie : elle porte l'environnement d'exemple et l'invitation « Crée ton compte pour enregistrer ».
@MainActor
@Observable
final class GuestTour {
    // Feuille d'invitation, ouverte par une écriture refusée.
    var isInvitationPresented = false

    // Les écrans de la visite : dépôts d'exemple, aucune requête.
    @ObservationIgnored let environment: AppEnvironment
    // La session de l'app, pour sortir de la visite.
    @ObservationIgnored private let session: SessionStore

    init(session: SessionStore, environment: AppEnvironment) {
        self.session = session
        self.environment = environment
    }

    func inviteToSignUp() {
        isInvitationPresented = true
    }

    // « Plus tard » : la feuille se ferme, la visite continue.
    func dismissInvitation() {
        isInvitationPresented = false
    }

    // « Créer un compte » : la visite s'arrête sur l'écran d'inscription.
    func createAccount() {
        isInvitationPresented = false
        session.endGuestTour(to: .signUp)
    }

    // « Quitter la visite » (onglet Objectifs) : retour à l'accueil.
    func leave() {
        isInvitationPresented = false
        session.endGuestTour(to: .welcome)
    }
}

// Règle unique des écritures, posée dans l'environnement SwiftUI (`\.writeAccess`) et lue par chaque vue avant
// d'ouvrir un éditeur, de supprimer ou d'enregistrer. Hors visite, l'action s'exécute ; pendant la visite,
// l'invitation à créer un compte s'ouvre à la place, et rien n'est enregistré.
struct WriteAccess: Sendable {
    private let tour: GuestTour?

    // Hors visite : toutes les écritures passent.
    static let granted = WriteAccess(tour: nil)

    init(tour: GuestTour?) {
        self.tour = tour
    }

    var isGuestTour: Bool { tour != nil }

    // À appeler avant toute écriture : `write` ne s'exécute que hors visite.
    @MainActor
    func perform(_ write: () -> Void) {
        if let tour {
            tour.inviteToSignUp()
        } else {
            write()
        }
    }

    // « Quitter la visite » ; sans effet hors visite.
    @MainActor
    func leaveTour() {
        tour?.leave()
    }
}
