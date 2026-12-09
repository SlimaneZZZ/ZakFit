import SwiftUI

// Pictogrammes maison (style emoji, comme les illustrations d'aliments et d'activités) du catalogue Pictograms :
// ils remplacent les SF Symbols qui servent d'illustration (tuiles des réglages, écrans vides, fiches d'accueil).
// Les SF Symbols restent pour les commandes et les petites icônes en ligne.
enum Pictogram: String, CaseIterable {
    case account
    case activity
    case archive
    case calendar
    case consent
    case diet
    case energy
    case favorite
    case goal
    case health
    case hidden
    case meal
    case notificationsOff = "notifications-off"
    case profile
    case reminder
    case scale

    // Nom de l'image dans le catalogue : `picto-<nom>`.
    var assetName: String { "picto-\(rawValue)" }
}

// Image du pictogramme dans un carré de `size` points. Décorative par défaut (le texte voisin porte le sens) ;
// l'appelant fixe la taille avec un `@ScaledMetric` pour suivre la taille de texte.
struct PictogramView: View {
    let pictogram: Pictogram
    let size: CGFloat
    var isAccessibilityHidden = true

    init(_ pictogram: Pictogram, size: CGFloat, isAccessibilityHidden: Bool = true) {
        self.pictogram = pictogram
        self.size = size
        self.isAccessibilityHidden = isAccessibilityHidden
    }

    var body: some View {
        Image(pictogram.assetName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(isAccessibilityHidden)
    }
}

// Pictogramme qui suit la taille de texte d'un style donné, pour les appelants sans `@ScaledMetric` à eux
// (icône d'un `ContentUnavailableView`, d'un `Label` dans un `switch`).
struct ScaledPictogramView: View {
    let pictogram: Pictogram
    @ScaledMetric private var size: CGFloat

    init(_ pictogram: Pictogram, size: CGFloat, relativeTo textStyle: Font.TextStyle) {
        self.pictogram = pictogram
        _size = ScaledMetric(wrappedValue: size, relativeTo: textStyle)
    }

    var body: some View {
        PictogramView(pictogram, size: size)
    }
}

// Taille de l'illustration d'un écran vide (`ContentUnavailableView`), comme le grand symbole qu'elle remplace.
enum PictogramSize {
    static let emptyState: CGFloat = 64
}

#if DEBUG
#Preview("Pictograms") {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: Spacing.md) {
        ForEach(Pictogram.allCases, id: \.self) { pictogram in
            VStack(spacing: Spacing.xs) {
                PictogramView(pictogram, size: 40)
                Text(verbatim: pictogram.rawValue)
                    .font(.caption2)
            }
        }
    }
    .padding()
}
#endif
