import SwiftUI

// Puce d'allergène ou de compatibilité du composant Figma Allergen Chip (5:85) : icône et texte, jamais la couleur seule.
// - allergen : allergène de l'aliment (gris) ;
// - alert : conflit avec le profil (jaune, triangle), aussi le badge de Food Row Alert=true (7:125) ;
// - notice : avis prudent de l'API (gris, « i »), par exemple « Certification non connue » (RG21).
// La variante Diet (vert, feuille) n'est pas utilisée : l'app ne déduit pas « Végétarien » (prudence RG21).
struct AllergenChip: View {
    enum Kind: Hashable, Sendable {
        case allergen
        case alert
        case notice
    }

    private let text: String
    private let kind: Kind

    // `text` est déjà traduit (libellé court du catalogue, ou nom venu de l'API).
    init(_ text: String, kind: Kind) {
        self.text = text
        self.kind = kind
    }

    init(_ item: AllergenChipItem) {
        self.init(item.text, kind: item.kind)
    }

    private var icon: String? {
        switch kind {
        case .allergen: nil
        case .alert: "exclamationmark.triangle.fill"
        case .notice: "info.circle"
        }
    }

    private var foreground: Color {
        switch kind {
        case .allergen, .notice: .textSecondary
        case .alert: .statusWarningText
        }
    }

    private var background: Color {
        switch kind {
        case .allergen, .notice: .fillSecondary
        case .alert: .statusWarningSoft
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xxs) {
            if let icon {
                Image(systemName: icon)
                    .accessibilityHidden(true)
            }
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(AppFont.captionEmphasized)
        .foregroundStyle(foreground)
        .padding(.horizontal, 10)
        .padding(.vertical, Spacing.xxs)
        .background(background, in: .rect(cornerRadius: 12, style: .continuous))
    }
}

// Une puce à afficher : texte déjà traduit et variante.
struct AllergenChipItem: Hashable, Sendable, Identifiable {
    let text: String
    let kind: AllergenChip.Kind

    var id: Self { self }
}

// Puces les unes à la suite des autres, à la ligne quand la place manque (grandes tailles de texte).
struct ChipFlow: Layout {
    var spacing: CGFloat = Spacing.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews: subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let itemWidth = min(size.width, width)
            if !current.indices.isEmpty, current.width + spacing + itemWidth > width {
                rows.append(current)
                current = Row()
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + itemWidth
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

#if DEBUG
#Preview("Allergen chips") {
    VStack(alignment: .leading, spacing: Spacing.md) {
        ChipFlow {
            AllergenChip("Gluten", kind: .allergen)
            AllergenChip("Arachides · ton allergie", kind: .alert)
            AllergenChip("Certification non connue", kind: .notice)
        }
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.bgGrouped)
}
#endif
