import SwiftUI

enum GlassIconButtonStyle {
    case regular
    case tinted
}

// Bouton rond en verre du composant Figma 5:61, pour la navigation et les contrôles flottants.
// Le verre système s'adapte seul à Réduire la transparence et à Augmenter le contraste.
struct GlassIconButton: View {
    private let systemImage: String
    private let label: LocalizedStringKey
    private let style: GlassIconButtonStyle
    private let action: @MainActor () -> Void

    init(
        _ label: LocalizedStringKey,
        systemImage: String,
        style: GlassIconButtonStyle = .regular,
        action: @escaping @MainActor () -> Void
    ) {
        self.label = label
        self.systemImage = systemImage
        self.style = style
        self.action = action
    }

    private var glass: Glass {
        style == .tinted ? .regular.tint(.accentDefault).interactive() : .regular.interactive()
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(style == .tinted ? Color.textOnAccent : Color.textPrimary)
                .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(glass, in: .circle)
        // Taille fixe comme les boutons de barre d'outils : la loupe d'accessibilité prend le relais.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(Text(label))
        .accessibilityShowsLargeContentViewer {
            Label(label, systemImage: systemImage)
        }
    }
}

#if DEBUG
#Preview("Glass icon button, light") {
    GlassIconButtonPreview()
        .preferredColorScheme(.light)
}

#Preview("Glass icon button, dark") {
    GlassIconButtonPreview()
        .preferredColorScheme(.dark)
}

private struct GlassIconButtonPreview: View {
    var body: some View {
        GlassEffectContainer(spacing: Spacing.lg) {
            HStack(spacing: Spacing.lg) {
                GlassIconButton(DemoText.key("Retour"), systemImage: "chevron.left") {}
                GlassIconButton(DemoText.key("Retour"), systemImage: "chevron.left", style: .tinted) {}
            }
        }
        .padding(Spacing.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bgGrouped)
    }
}
#endif
