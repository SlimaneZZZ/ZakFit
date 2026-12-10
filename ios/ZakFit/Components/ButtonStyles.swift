import SwiftUI

// Boutons du composant Figma 5:52. Le style Glass de Figma correspond à .buttonStyle(.glass),
// réservé aux contrôles posés sur le contenu.

// Dégradé orange, liseré foncé, halo orange, libellé sombre (contraste 6:1).
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FilledButtonBody(
            configuration: configuration,
            fill: AnyShapeStyle(LinearGradient(
                colors: [.primaryGradientTop, .primaryGradientBottom],
                startPoint: .top,
                endPoint: .bottom
            )),
            border: Color.primaryBorder.opacity(0.55),
            borderWidth: 1.5,
            labelColor: .textOnAccent,
            shadow: Color.accentDefault.opacity(0.32),
            shadowRadius: 8,
            shadowY: 6,
            highlightOpacity: 0.45
        )
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FilledButtonBody(
            configuration: configuration,
            fill: AnyShapeStyle(Color.fillSecondary),
            border: .borderSeparator,
            borderWidth: 1,
            labelColor: .textTint,
            shadow: .black.opacity(0.08),
            shadowRadius: 4,
            shadowY: 3,
            highlightOpacity: 0.6
        )
    }
}

struct DestructiveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FilledButtonBody(
            configuration: configuration,
            fill: AnyShapeStyle(Color.statusDangerSoft),
            border: .statusDanger,
            borderWidth: 1,
            labelColor: .statusDangerText,
            shadow: .black.opacity(0.08),
            shadowRadius: 4,
            shadowY: 3,
            highlightOpacity: 0.6
        )
    }
}

// Style Plain de Figma : le libellé seul, couleur des liens.
struct TextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TextButtonBody(configuration: configuration)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primaryAction: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondaryAction: SecondaryButtonStyle { SecondaryButtonStyle() }
}

extension ButtonStyle where Self == DestructiveButtonStyle {
    static var destructiveAction: DestructiveButtonStyle { DestructiveButtonStyle() }
}

extension ButtonStyle where Self == TextButtonStyle {
    static var textAction: TextButtonStyle { TextButtonStyle() }
}

private struct FilledButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let fill: AnyShapeStyle
    let border: Color
    let borderWidth: CGFloat
    let labelColor: Color
    let shadow: Color
    let shadowRadius: CGFloat
    let shadowY: CGFloat
    let highlightOpacity: Double

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
    }

    var body: some View {
        configuration.label
            .font(AppFont.headline)
            .foregroundStyle(labelColor)
            .multilineTextAlignment(.center)
            .padding(.vertical, Spacing.xs)
            .padding(.horizontal, Spacing.lg)
            .frame(maxWidth: .infinity, minHeight: Metrics.buttonHeight)
            .background {
                shape
                    .fill(fill)
                    .overlay { shape.strokeBorder(border, lineWidth: borderWidth) }
                    .overlay {
                        // Liseré clair du haut (ombre intérieure de Figma), atténué en sombre.
                        shape
                            .inset(by: borderWidth)
                            .stroke(
                                LinearGradient(
                                    colors: [.white.opacity(highlight), .clear],
                                    startPoint: .top,
                                    endPoint: .center
                                ),
                                lineWidth: 1.5
                            )
                    }
                    .shadow(color: shadow, radius: shadowRadius, y: shadowY)
            }
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : disabledOpacity)
    }

    // 40 % comme Figma ; un peu plus en sombre, où le libellé disparaissait presque.
    private var disabledOpacity: Double {
        colorScheme == .dark ? 0.55 : 0.4
    }

    private var highlight: Double {
        colorScheme == .dark ? highlightOpacity * 0.25 : highlightOpacity
    }
}

private struct TextButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(AppFont.headline)
            .foregroundStyle(.textTint)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Spacing.xs)
            .frame(minHeight: Metrics.minTapTarget)
            .contentShape(.rect)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
    }
}

#if DEBUG
#Preview("Buttons, light") {
    ButtonStylesPreview()
        .preferredColorScheme(.light)
}

#Preview("Buttons, dark") {
    ButtonStylesPreview()
        .preferredColorScheme(.dark)
}

private struct ButtonStylesPreview: View {
    var body: some View {
        VStack(spacing: Spacing.md) {
            Button(DemoText.key("Ajouter un repas")) {}
                .buttonStyle(.primaryAction)
            Button(DemoText.key("Ajouter un repas")) {}
                .buttonStyle(.secondaryAction)
            Button(DemoText.key("Supprimer le compte")) {}
                .buttonStyle(.destructiveAction)
            Button(DemoText.key("J'ai déjà un compte")) {}
                .buttonStyle(.textAction)
            Button(DemoText.key("Ajouter un repas")) {}
                .buttonStyle(.primaryAction)
                .disabled(true)
        }
        .padding(Spacing.screenMargin)
        .frame(maxHeight: .infinity)
        .background(.bgGrouped)
    }
}
#endif
