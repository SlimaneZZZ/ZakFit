import SwiftUI

// Titre des onglets sur écran large (iPad, iPhone Duo ouvert). Le contenu y tient dans une colonne centrée de
// 640 pt, alors que la barre de navigation garde son titre au bord gauche de l'écran, en grand comme en petit.
// En largeur `regular`, le titre quitte donc la barre et s'affiche en tête de la colonne, comme l'en-tête
// d'Aujourd'hui. Sur iPhone (largeur `compact`), rien ne change : grand titre système.
//
// Les deux pièces vont ensemble : `WideScreenTitle` en premier élément de la colonne, `wideScreenTitleBar()` à côté
// de `navigationTitle` (le titre reste déclaré pour le bouton retour des écrans poussés).
struct WideScreenTitle: View {
    let title: LocalizedStringKey
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        if horizontalSizeClass == .regular {
            Text(title)
                .font(AppFont.largeTitle)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct WideScreenTitleBarModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        let isWide = horizontalSizeClass == .regular
        content
            .navigationBarTitleDisplayMode(isWide ? .inline : .large)
            .toolbar(removing: isWide ? .title : nil)
    }
}

extension View {
    // À poser sur l'écran racine d'un onglet, à côté de `navigationTitle`, avec `WideScreenTitle` dans la colonne.
    func wideScreenTitleBar() -> some View {
        modifier(WideScreenTitleBarModifier())
    }
}
