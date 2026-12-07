import SwiftUI

// Les couleurs viennent du catalogue Assets (ensembles Any / Dark) : Xcode génère
// Color.bgSurface, Color.textPrimary… et leurs équivalents ShapeStyle (.foregroundStyle(.textSecondary)).

// Figma n'expose que xs (8) et lg (20) : le reste complète une échelle de 4 en 4.
enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 40

    // Écarts relevés sur les écrans de Figma.
    static let labelToField: CGFloat = 6
    static let betweenFields: CGFloat = 16
    static let screenMargin: CGFloat = 24
}

enum Radius {
    static let stepSegment: CGFloat = 2
    static let checkbox: CGFloat = 7
    static let iconTile: CGFloat = 12
    static let banner: CGFloat = 14
    static let field: CGFloat = 16
    static let card: CGFloat = 20
    // Moitié de la hauteur d'un bouton (50) : une capsule qui reste un rectangle arrondi
    // quand le libellé passe sur deux lignes en grande taille de texte.
    static let button: CGFloat = 25
    static let full: CGFloat = 999
}

enum Metrics {
    static let buttonHeight: CGFloat = 50
    static let fieldHeight: CGFloat = 52
    static let minTapTarget: CGFloat = 44
}
