import SwiftUI
import Synchronization
import UIKit

// Tuile d'un type d'activité (40 pt dans une ligne ; fond accent/soft) : l'illustration `activity-<code Compendium>`
// du catalogue ActivityPictures, comme pour les aliments, ou le pictogramme de la catégorie si elle manque
// (type archivé, absent du référentiel chargé).
struct ActivityPicture: View {
    let compendiumCode: String?
    let categoryCode: String?
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let imageName = ActivityPictureCatalog.imageName(for: compendiumCode) {
                Image(imageName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 5 / 6, height: size * 5 / 6)
            } else {
                Image(systemName: ActivityIcon.name(categoryCode: categoryCode ?? ""))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.accentStrong)
            }
        }
        .frame(width: size, height: size)
        .background(.accentSoft, in: .rect(cornerRadius: Radius.iconTile, style: .continuous))
        .accessibilityHidden(true)
    }
}

// Illustrations présentes dans l'app, par code Compendium : le catalogue n'est lu qu'une fois par code.
enum ActivityPictureCatalog {
    private static let known = Mutex<[String: Bool]>([:])

    static func imageName(for compendiumCode: String?) -> String? {
        guard let compendiumCode, !compendiumCode.isEmpty else { return nil }
        let name = "activity-\(compendiumCode)"
        if let exists = known.withLock({ $0[compendiumCode] }) {
            return exists ? name : nil
        }
        let exists = UIImage(named: name) != nil
        known.withLock { $0[compendiumCode] = exists }
        return exists ? name : nil
    }
}

#if DEBUG
#Preview("Activity pictures") {
    HStack(spacing: Spacing.sm) {
        ActivityPicture(compendiumCode: "12050", categoryCode: "cardio")
        ActivityPicture(compendiumCode: "02054", categoryCode: "strength")
        ActivityPicture(compendiumCode: nil, categoryCode: "yoga")
    }
    .padding()
}
#endif
