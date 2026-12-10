import SwiftUI
import Synchronization
import UIKit

// Ligne d'aliment du composant Figma Food Row (7:125) : illustration, nom, détail et énergie.
// Avec des badges, c'est la variante Alert=true (« ⚠ Arachides · ton allergie ») sous le détail.
struct FoodRow: View {
    private let name: String
    private let detail: Text
    private let energy: Text
    private let ciqualCode: String?
    private let badges: [AllergenChipItem]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // `name` est une donnée (nom d'aliment), affichée telle quelle ; `detail` et `energy` sont déjà mis en forme.
    init(name: String, detail: Text, energy: Text, ciqualCode: String?, badges: [AllergenChipItem] = []) {
        self.name = name
        self.detail = detail
        self.energy = energy
        self.ciqualCode = ciqualCode
        self.badges = badges
    }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.sm))
        layout {
            HStack(spacing: Spacing.sm) {
                FoodPicture(ciqualCode: ciqualCode)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .font(AppFont.body)
                        .foregroundStyle(.textPrimary)
                    detail
                        .font(AppFont.footnote)
                        .foregroundStyle(.textSecondary)
                    if !badges.isEmpty {
                        ChipFlow(spacing: Spacing.xxs) {
                            ForEach(badges) { badge in
                                AllergenChip(badge)
                            }
                        }
                        .padding(.top, Spacing.xxs)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            energy
                .font(AppFont.subheadlineEmphasized)
                .foregroundStyle(.textPrimary)
                .monospacedDigit()
                .padding(.leading, dynamicTypeSize.isAccessibilitySize ? 48 + Spacing.sm : 0)
        }
        .padding(.vertical, Spacing.sm)
        .padding(.horizontal, Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

// Tuile de l'illustration (48 pt dans une ligne, 88 pt dans la fiche ; fond accent/soft) : l'image `ciqual-<code>`
// du catalogue FoodPictures, ou une icône de repli pour un aliment sans illustration ou personnalisé.
struct FoodPicture: View {
    let ciqualCode: String?
    var size: CGFloat = 48

    var body: some View {
        Group {
            if let imageName = FoodPictureCatalog.imageName(for: ciqualCode) {
                Image(imageName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 5 / 6, height: size * 5 / 6)
            } else {
                Image(systemName: "fork.knife")
                    .font(size > 60 ? .largeTitle : .title3)
                    .foregroundStyle(.accentStrong)
            }
        }
        .frame(width: size, height: size)
        .background(.accentSoft, in: .rect(cornerRadius: size > 60 ? Radius.card : Radius.banner, style: .continuous))
        .accessibilityHidden(true)
    }
}

// Illustrations présentes dans l'app, par code CIQUAL : le catalogue d'images n'est lu qu'une fois par code,
// pas à chaque calcul d'une vue (défilement de la recherche).
enum FoodPictureCatalog {
    private static let known = Mutex<[String: Bool]>([:])

    static func imageName(for ciqualCode: String?) -> String? {
        guard let ciqualCode, !ciqualCode.isEmpty else { return nil }
        let name = "ciqual-\(ciqualCode)"
        if let exists = known.withLock({ $0[ciqualCode] }) {
            return exists ? name : nil
        }
        let exists = UIImage(named: name) != nil
        known.withLock { $0[ciqualCode] = exists }
        return exists ? name : nil
    }
}

#if DEBUG
#Preview("Food rows, light") {
    FoodRowPreview()
}

#Preview("Food rows, dark") {
    FoodRowPreview()
        .preferredColorScheme(.dark)
}

private struct FoodRowPreview: View {
    var body: some View {
        VStack(spacing: 0) {
            FoodRow(name: "Banane", detail: Text(verbatim: "1 moyenne · 120 g"), energy: Text(verbatim: "109 kcal"), ciqualCode: "13005")
            Divider().padding(.leading, Spacing.md)
            FoodRow(name: "Pancakes protéinés maison", detail: Text(verbatim: "Pour 100 g"), energy: Text(verbatim: "220 kcal"), ciqualCode: nil)
            Divider().padding(.leading, Spacing.md)
            FoodRow(
                name: "Beurre de cacahuète ou pâte d'arachide",
                detail: Text(verbatim: "Pour 100 g"),
                energy: Text(verbatim: "643 kcal"),
                ciqualCode: "15202",
                badges: [AllergenChipItem(text: "Arachides · ton allergie", kind: .alert)]
            )
        }
        .card(padding: 0)
        .padding(Spacing.screenMargin)
        .frame(maxHeight: .infinity)
        .background(.bgGrouped)
    }
}
#endif
