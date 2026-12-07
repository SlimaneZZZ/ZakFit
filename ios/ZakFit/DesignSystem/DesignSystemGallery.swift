import SwiftUI

// Galerie et textes de démonstration : seulement dans les builds de développement.
#if DEBUG
// Textes de démonstration des aperçus et de la galerie. Passer par une variable String
// évite qu'Xcode les extraie dans Localizable.xcstrings.
enum DemoText {
    static func key(_ text: String) -> LocalizedStringKey {
        LocalizedStringKey(text)
    }

    static func resource(_ text: String) -> LocalizedStringResource {
        LocalizedStringResource(String.LocalizationValue(text))
    }
}

enum DesignSystemGallerySection: String, CaseIterable, Identifiable {
    case colors
    case typography
    case buttons
    case fields
    case controls

    var id: Self { self }
}

// Vue de démonstration du design system, hors parcours de l'app.
struct DesignSystemGallery: View {
    private enum DemoField: Hashable {
        case email
        case password
    }

    var sections: [DesignSystemGallerySection] = DesignSystemGallerySection.allCases
    var focusesPasswordField = false

    @State private var email = ""
    @State private var wrongEmail = "zak@exemple"
    @State private var password = "motdepasse"
    @State private var isAdult = true
    @State private var acceptsTerms = false
    @FocusState private var focusedField: DemoField?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxl) {
                ForEach(sections) { section in
                    switch section {
                    case .colors: colors
                    case .typography: typography
                    case .buttons: buttons
                    case .fields: fields
                    case .controls: controls
                    }
                }
            }
            .padding(Spacing.screenMargin)
        }
        .background(.bgGrouped)
        .task {
            if focusesPasswordField { focusedField = .password }
        }
    }

    private var colors: some View {
        GallerySection(title: "Colors") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Spacing.sm)], spacing: Spacing.sm) {
                ForEach(Self.palette, id: \.name) { token in
                    HStack(spacing: Spacing.xs) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(token.color)
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(.borderSeparator, lineWidth: 0.5)
                            }
                            .frame(width: 28, height: 28)
                        Text(verbatim: token.name)
                            .font(AppFont.caption)
                            .foregroundStyle(.textPrimary)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private var typography: some View {
        GallerySection(title: "Typography") {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(verbatim: "Large Title").font(AppFont.largeTitle)
                Text(verbatim: "Title 1").font(AppFont.title1)
                Text(verbatim: "Headline").font(AppFont.headline)
                Text(verbatim: "Body").font(AppFont.body)
                Text(verbatim: "Subheadline").font(AppFont.subheadline)
                Text(verbatim: "Subheadline Emphasized").font(AppFont.subheadlineEmphasized)
                Text(verbatim: "Footnote").font(AppFont.footnote).foregroundStyle(.textSecondary)
                Text(verbatim: "Caption 1").font(AppFont.caption).foregroundStyle(.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: Spacing.md) {
                    Text(verbatim: "2 440").numberFont(.hero)
                    Text(verbatim: "293").numberFont(.large)
                    Text(verbatim: "92 g").numberFont(.medium)
                }
            }
            .foregroundStyle(.textPrimary)
        }
    }

    private var buttons: some View {
        GallerySection(title: "Buttons") {
            VStack(spacing: Spacing.md) {
                Button(DemoText.key("Créer un compte")) {}
                    .buttonStyle(.primaryAction)
                Button(DemoText.key("J'ai déjà un compte")) {}
                    .buttonStyle(.secondaryAction)
                Button(DemoText.key("Supprimer le compte")) {}
                    .buttonStyle(.destructiveAction)
                Button(DemoText.key("Mot de passe oublié")) {}
                    .buttonStyle(.textAction)
                Button(DemoText.key("Créer un compte")) {}
                    .buttonStyle(.primaryAction)
                    .disabled(true)
                // Verre système (style Glass de Figma) : seulement pour un contrôle posé sur le contenu.
                Button(DemoText.key("Plus tard")) {}
                    .buttonStyle(.glass)
            }
        }
    }

    private var fields: some View {
        GallerySection(title: "Fields") {
            VStack(spacing: Spacing.betweenFields) {
                LabeledField(
                    DemoText.key("Adresse e-mail"),
                    text: $email,
                    prompt: DemoText.resource("zak@exemple.fr"),
                    systemImage: "envelope",
                    focus: $focusedField,
                    equals: .email
                )
                LabeledField(
                    DemoText.key("Mot de passe"),
                    text: $password,
                    systemImage: "lock",
                    kind: .secure,
                    focus: $focusedField,
                    equals: .password
                )
                LabeledField(
                    DemoText.key("Adresse e-mail"),
                    text: $wrongEmail,
                    systemImage: "envelope",
                    errorMessage: DemoText.resource("Format attendu : nom@domaine.fr")
                )
            }
        }
    }

    private var controls: some View {
        GallerySection(title: "Controls and content") {
            VStack(alignment: .leading, spacing: Spacing.md) {
                VStack(spacing: 0) {
                    Toggle(DemoText.key("J'ai 18 ans ou plus"), isOn: $isAdult)
                    Toggle(DemoText.key("J'accepte les conditions d'utilisation"), isOn: $acceptsTerms)
                }
                .toggleStyle(.checkbox)

                GlassEffectContainer(spacing: Spacing.md) {
                    HStack(spacing: Spacing.md) {
                        GlassIconButton(DemoText.key("Retour"), systemImage: "chevron.left") {}
                        GlassIconButton(DemoText.key("Ajouter"), systemImage: "plus", style: .tinted) {}
                    }
                }

                ErrorBanner(verbatim: "Email ou mot de passe incorrect")

                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(verbatim: "Objectif du jour")
                        .font(AppFont.headline)
                        .foregroundStyle(.textPrimary)
                    Text(verbatim: "2 440 kcal")
                        .numberFont(.large)
                        .foregroundStyle(.textTint)
                }
                .card()

                LogoView(height: 96)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private static var palette: [(name: String, color: Color)] {
        [
            ("BgGrouped", .bgGrouped), ("BgSurface", .bgSurface),
            ("TextPrimary", .textPrimary), ("TextSecondary", .textSecondary),
            ("TextTertiary", .textTertiary), ("TextTint", .textTint),
            ("TextOnAccent", .textOnAccent), ("IconSecondary", .iconSecondary),
            ("AccentDefault", .accentDefault), ("AccentStrong", .accentStrong),
            ("AccentSoft", .accentSoft), ("FillSecondary", .fillSecondary),
            ("BorderSeparator", .borderSeparator), ("GlassFill", .glassFill),
            ("GlassStroke", .glassStroke), ("StatusDanger", .statusDanger),
            ("StatusDangerText", .statusDangerText), ("StatusDangerSoft", .statusDangerSoft),
            ("StatusSuccessText", .statusSuccessText), ("StatusSuccessSoft", .statusSuccessSoft),
        ]
    }
}

private struct GallerySection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            Text(verbatim: title)
                .font(AppFont.title1)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

#Preview("Gallery, light") {
    DesignSystemGallery()
        .preferredColorScheme(.light)
}

#Preview("Gallery, dark") {
    DesignSystemGallery()
        .preferredColorScheme(.dark)
}
#endif
