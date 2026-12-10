import SwiftUI

// Carte groupée (effet Card/Soft de Figma) : surface opaque, contour fin et ombre douce.
// Du contenu, donc jamais de verre.
private struct CardModifier: ViewModifier {
    let padding: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bgSurface, in: shape)
            .overlay { shape.strokeBorder(.borderSeparator, lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
            .shadow(color: .black.opacity(0.07), radius: 9, y: 6)
    }
}

extension View {
    func card(padding: CGFloat = Spacing.md) -> some View {
        modifier(CardModifier(padding: padding))
    }
}

#Preview("Card, light") {
    CardPreview()
        .preferredColorScheme(.light)
}

#Preview("Card, dark") {
    CardPreview()
        .preferredColorScheme(.dark)
}

private struct CardPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(verbatim: "Objectif du jour")
                .font(AppFont.headline)
                .foregroundStyle(.textPrimary)
            Text(verbatim: "2 440")
                .numberFont(.large)
                .foregroundStyle(.textPrimary)
            Text(verbatim: "kcal")
                .font(AppFont.subheadline)
                .foregroundStyle(.textSecondary)
        }
        .card()
        .padding(Spacing.screenMargin)
        .frame(maxHeight: .infinity)
        .background(.bgGrouped)
    }
}
