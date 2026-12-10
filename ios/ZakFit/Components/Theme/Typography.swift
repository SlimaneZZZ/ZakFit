import SwiftUI

// Styles iOS/* de Figma (Inter dans l'outil) rendus en police système :
// chaque style part d'un style de texte, donc suit Dynamic Type.
enum AppFont {
    static let largeTitle = Font.largeTitle.bold()
    static let title1 = Font.title.bold()
    static let headline = Font.headline
    static let body = Font.body
    static let subheadline = Font.subheadline
    static let subheadlineEmphasized = Font.subheadline.weight(.semibold)
    static let footnote = Font.footnote
    static let caption = Font.caption
    static let captionEmphasized = Font.caption.weight(.semibold)
}

// Styles Numbers/* (Nunito dans Figma) : police système arrondie.
enum NumberStyle {
    case hero
    case large
    case medium

    fileprivate var size: CGFloat {
        switch self {
        case .hero: 44
        case .large: 28
        case .medium: 20
        }
    }

    fileprivate var weight: Font.Weight {
        switch self {
        case .hero, .large: .heavy
        case .medium: .bold
        }
    }

    fileprivate var relativeTextStyle: Font.TextStyle {
        switch self {
        case .hero: .largeTitle
        case .large: .title
        case .medium: .title3
        }
    }
}

private struct NumberFontModifier: ViewModifier {
    let style: NumberStyle
    @ScaledMetric private var size: CGFloat

    init(style: NumberStyle) {
        self.style = style
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTextStyle)
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: style.weight, design: .rounded))
            .monospacedDigit()
    }
}

extension View {
    // Taille fixe de Figma, mise à l'échelle avec Dynamic Type.
    func numberFont(_ style: NumberStyle) -> some View {
        modifier(NumberFontModifier(style: style))
    }
}
