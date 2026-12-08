import SwiftUI

// Capsule de choix du composant Figma Filter Pill (5:66) : verre, orange quand elle est choisie.
// À poser dans un GlassEffectContainer quand plusieurs capsules se suivent.
struct FilterPill: View {
    private let title: Text
    private let isSelected: Bool
    private let action: @MainActor () -> Void

    init(_ title: Text, isSelected: Bool, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.action = action
    }

    private var glass: Glass {
        isSelected ? .regular.tint(.accentDefault).interactive() : .regular.interactive()
    }

    // Capsule dessinée de 36 pt de haut ; zone touchable de 44 pt (Metrics.minTapTarget), 4 pt de plus en haut et en bas.
    var body: some View {
        Button(action: action) {
            title
                .font(AppFont.subheadlineEmphasized)
                .foregroundStyle(isSelected ? Color.textOnAccent : Color.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, Spacing.md)
                .frame(minHeight: 36)
                .glassEffect(glass, in: .capsule)
                .padding(.vertical, (Metrics.minTapTarget - 36) / 2)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#if DEBUG
#Preview("Filter pills") {
    GlassEffectContainer(spacing: Spacing.xs) {
        HStack(spacing: Spacing.xs) {
            FilterPill(Text(verbatim: "Petit-déjeuner"), isSelected: false) {}
            FilterPill(Text(verbatim: "Déjeuner"), isSelected: true) {}
        }
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.bgGrouped)
}
#endif
