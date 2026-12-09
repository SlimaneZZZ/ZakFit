import SwiftUI

extension EnvironmentValues {
    // Règle des écritures (GuestTour.swift) : `.granted` hors visite.
    @Entry var writeAccess: WriteAccess = .granted
}

// Visite sans compte (cas « Découvrir l'app ») : les vrais onglets sur l'environnement d'exemple. Une écriture refusée
// ouvre l'invitation, posée ici une seule fois au-dessus des onglets.
struct GuestTourView: View {
    @Bindable var tour: GuestTour

    var body: some View {
        MainTabView(environment: tour.environment)
            .environment(\.writeAccess, WriteAccess(tour: tour))
            .sheet(isPresented: $tour.isInvitationPresented) {
                GuestInvitationSheet(
                    onCreateAccount: { tour.createAccount() },
                    onLater: { tour.dismissInvitation() }
                )
            }
    }
}

// Bandeau permanent en haut de chaque onglet de la visite. Hors visite, rien ne change.
extension View {
    func guestTourBanner() -> some View {
        modifier(GuestTourBannerModifier())
    }
}

private struct GuestTourBannerModifier: ViewModifier {
    @Environment(\.writeAccess) private var writeAccess

    func body(content: Content) -> some View {
        if writeAccess.isGuestTour {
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

// Feuille « Crée ton compte pour enregistrer », ouverte par chaque écriture pendant la visite.
struct GuestInvitationSheet: View {
    let onCreateAccount: () -> Void
    let onLater: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.lg) {
                LogoView(height: 64)
                    .accessibilityHidden(true)
                VStack(spacing: Spacing.xs) {
                    Text("Crée ton compte pour enregistrer", comment: "Titre de la feuille ouverte par une écriture pendant la visite sans compte.")
                        .font(AppFont.title1)
                        .foregroundStyle(.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Ici, tout est un exemple : rien n'est enregistré. Avec un compte, tu notes tes vrais repas, tes séances et ton poids.", comment: "Texte de la feuille d'invitation de la visite sans compte.")
                        .font(AppFont.body)
                        .foregroundStyle(.textSecondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: Spacing.xs) {
                    Button("Créer un compte", action: onCreateAccount)
                        .buttonStyle(.primaryAction)
                        .accessibilityIdentifier("guestTour.createAccount")
                    Button("Plus tard", action: onLater)
                        .buttonStyle(.textAction)
                        .accessibilityIdentifier("guestTour.later")
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.top, Spacing.xl)
            .padding(.bottom, Spacing.lg)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(.bgSurface)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("guestTour.invitation")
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

#Preview("Invitation, dark") {
    Color.bgGrouped
        .sheet(isPresented: .constant(true)) {
            GuestInvitationSheet(onCreateAccount: {}, onLater: {})
        }
        .preferredColorScheme(.dark)
}
#endif
