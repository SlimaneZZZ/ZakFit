import SwiftUI

enum LegalDocument: String, Hashable, Identifiable, CaseIterable {
    case terms
    case privacy

    var id: Self { self }

    // Liens de la mention de l'inscription : zakfit-legal://terms et zakfit-legal://privacy.
    init?(url: URL) {
        guard url.scheme == "zakfit-legal", let host = url.host(), let document = LegalDocument(rawValue: host) else {
            return nil
        }
        self = document
    }

    var title: LocalizedStringKey {
        switch self {
        case .terms: "Conditions d'utilisation"
        case .privacy: "Politique de confidentialité"
        }
    }
}

// Textes courts écrits d'après les choix du projet (contrat du socle, décision 7).
struct LegalSheet: View {
    @State private var document: LegalDocument
    @Environment(\.dismiss) private var dismiss

    init(initialDocument: LegalDocument) {
        self.document = initialDocument
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.lg) {
                    Picker("Document", selection: $document) {
                        ForEach(LegalDocument.allCases) { document in
                            Text(document.title).tag(document)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch document {
                    case .terms: TermsText()
                    case .privacy: PrivacyText()
                    }

                    Text("Version du 6 décembre 2026.")
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                }
                .padding(Spacing.screenMargin)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(.bgGrouped)
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .close) { dismiss() }
                        .accessibilityIdentifier("legal.close")
                }
            }
        }
    }
}

private struct TermsText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            LegalSection(title: "Une app de formation") {
                Text("ZakFit est une application réalisée dans le cadre d'une formation. Elle aide à suivre ses repas, ses activités et un objectif calorique.")
            }
            LegalSection(title: "Pas un avis médical") {
                Text("ZakFit ne remplace pas un avis médical. Les valeurs calculées sont des estimations faites pour une population, pas pour une personne. Pour toute question de santé, adresse-toi à un professionnel.")
            }
            LegalSection(title: "Ton compte") {
                Text("L'inscription est réservée aux personnes de 18 ans ou plus. Ton compte est personnel. Un compte peut être bloqué ou suspendu en cas d'usage abusif.")
            }
            LegalSection(title: "Fin du compte") {
                Text("Tu peux supprimer ton compte à tout moment depuis les réglages. Toutes tes données sont alors effacées du serveur ZakFit.")
            }
        }
    }
}

private struct PrivacyText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md) {
            LegalSection(title: "Ce qui est enregistré") {
                Text("Ton prénom, ton nom, ton email, ton mot de passe (jamais en clair) et ce que tu saisis : repas, activités, objectifs.")
            }
            LegalSection(title: "Tes données de santé") {
                Text("Année de naissance, sexe, taille, poids, niveau d'activité, régimes et allergènes sont des données de santé. Elles ne sont enregistrées qu'avec ton accord explicite, demandé à part.")
            }
            LegalSection(title: "Ce qui sort de ton appareil") {
                Text("Tes saisies sont envoyées au serveur ZakFit. Les données lues dans Santé sont copiées sur le serveur ZakFit, seulement avec ton accord. Les photos de repas ne quittent jamais ton appareil. Sur ton appareil, l'app ne garde que ton jeton de connexion, dans le Trousseau.")
            }
            LegalSection(title: "Conservation et effacement") {
                Text("Tes données sont gardées tant que ton compte existe. Si tu retires ton accord santé, tes données de santé sont effacées. Si tu supprimes ton compte, toutes tes données sont effacées. Ce qui est dans l'app Santé reste à toi.")
            }
            LegalSection(title: "Partage") {
                Text("Rien n'est vendu ni partagé. Sans ton nom, tes données comptent dans des statistiques globales, par groupes d'au moins 5 personnes.")
            }
        }
    }
}

private struct LegalSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(AppFont.headline)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            content
                .font(AppFont.body)
                .foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }
}

#Preview("Terms, light") {
    LegalSheet(initialDocument: .terms)
}

#Preview("Privacy, dark") {
    LegalSheet(initialDocument: .privacy)
        .preferredColorScheme(.dark)
}
