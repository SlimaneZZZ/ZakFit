import SwiftUI

// Logo de Figma (3:2), logo et slogan. La variante sombre éclaircit le gris de « FIT » et du slogan.
// Le slogan est dans l'image : il reste en français dans toutes les langues.
struct LogoView: View {
    var height: CGFloat = 120

    var body: some View {
        Image(.logo)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .accessibilityLabel(Text(verbatim: "ZakFit"))
    }
}

#Preview("Logo, light") {
    LogoView()
        .padding(Spacing.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bgSurface)
        .preferredColorScheme(.light)
}

#Preview("Logo, dark") {
    LogoView()
        .padding(Spacing.screenMargin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bgSurface)
        .preferredColorScheme(.dark)
}
