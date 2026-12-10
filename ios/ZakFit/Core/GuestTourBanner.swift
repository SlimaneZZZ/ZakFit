import SwiftUI

// Bandeau permanent en haut de chaque onglet de la visite. Hors visite, rien ne change.
extension View {
    func guestTourBanner() -> some View {
        modifier(GuestTourBannerModifier())
    }
}

private struct GuestTourBannerModifier: ViewModifier {
    @Environment(SessionStore.self) private var sessionStore

    func body(content: Content) -> some View {
        if sessionStore.isGuest {
            // Au-dessus de la pile de navigation, et non en encart de zone sûre : la barre de navigation (et son « + »)
            // se place alors sous le bandeau au lieu de passer dessous.
            VStack(spacing: 0) {
                GuestTourBanner()
                content
            }
        } else {
            content
        }
    }
}

// « Exemple · Crée ton compte pour commencer » : sur toute la largeur, texte dans la colonne de 640 pt des onglets.
struct GuestTourBanner: View {
    var body: some View {
        Label {
            Text("Exemple · Crée ton compte pour commencer", comment: "Bandeau permanent en haut des onglets de la visite sans compte : les données affichées sont fictives.")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "eye")
                .foregroundStyle(.accentStrong)
        }
        .font(AppFont.subheadlineEmphasized)
        .foregroundStyle(.textPrimary)
        .padding(.horizontal, Spacing.screenMargin)
        .padding(.vertical, Spacing.xs)
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity)
        .background(Color.accentSoft, ignoresSafeAreaEdges: .top)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("guestTour.banner")
    }
}

// Alerte « Crée ton compte pour enregistrer », ouverte par chaque écriture pendant la visite (posée par ContentView).
extension View {
    func guestSignUpAlert() -> some View {
        modifier(GuestSignUpAlertModifier())
    }
}

private struct GuestSignUpAlertModifier: ViewModifier {
    @Environment(SessionStore.self) private var sessionStore

    func body(content: Content) -> some View {
        @Bindable var sessionStore = sessionStore
        content
            .alert(Text("Crée ton compte pour enregistrer", comment: "Titre de l'alerte ouverte par une écriture pendant la visite sans compte."), isPresented: $sessionStore.showSignUpAlert) {
                Button("Créer un compte") { sessionStore.leaveGuestTour(toSignUp: true) }
                    .accessibilityIdentifier("guestTour.createAccount")
                Button("Plus tard", role: .cancel) {}
                    .accessibilityIdentifier("guestTour.later")
            } message: {
                Text("Ici, tout est un exemple : rien n'est enregistré. Avec un compte, tu notes tes vrais repas, tes séances et ton poids.", comment: "Texte de l'alerte de la visite sans compte.")
            }
    }
}

#if DEBUG
#Preview("Guest tour banner") {
    VStack(spacing: 0) {
        GuestTourBanner()
        Spacer()
    }
    .background(.bgGrouped)
}
#endif
