import Foundation

// Libellés courts des 14 allergènes réglementaires (RG17), par `code` stable de l'API.
// Le nom réglementaire (« Céréales contenant du gluten ») est trop long pour une puce (Figma : « Gluten »).
enum AllergenLabel {
    static func short(code: String) -> LocalizedStringResource? {
        switch code {
        case "gluten": LocalizedStringResource("Gluten", comment: "Allergène, libellé court d'une puce.")
        case "crustaces": LocalizedStringResource("Crustacés", comment: "Allergène, libellé court d'une puce.")
        case "oeufs": LocalizedStringResource("Œufs", comment: "Allergène, libellé court d'une puce.")
        case "poisson": LocalizedStringResource("Poisson", comment: "Allergène, libellé court d'une puce.")
        case "arachides": LocalizedStringResource("Arachides", comment: "Allergène, libellé court d'une puce.")
        case "soja": LocalizedStringResource("Soja", comment: "Allergène, libellé court d'une puce.")
        case "lait": LocalizedStringResource("Lait", comment: "Allergène, libellé court d'une puce.")
        case "fruits_a_coque": LocalizedStringResource("Fruits à coque", comment: "Allergène, libellé court d'une puce.")
        case "celeri": LocalizedStringResource("Céleri", comment: "Allergène, libellé court d'une puce.")
        case "moutarde": LocalizedStringResource("Moutarde", comment: "Allergène, libellé court d'une puce.")
        case "sesame": LocalizedStringResource("Sésame", comment: "Allergène, libellé court d'une puce.")
        case "sulfites": LocalizedStringResource("Sulfites", comment: "Allergène, libellé court d'une puce.")
        case "lupin": LocalizedStringResource("Lupin", comment: "Allergène, libellé court d'une puce.")
        case "mollusques": LocalizedStringResource("Mollusques", comment: "Allergène, libellé court d'une puce.")
        default: nil
        }
    }

    // Libellé court, sinon le nom de l'API dans la langue de l'app, sinon le code.
    static func text(code: String, name: LocalizedName? = nil) -> String {
        if let short = short(code: code) { return String(localized: short) }
        return name?.localized ?? code
    }
}

// Badge de compatibilité d'un aliment avec le profil (RG21) : conflit (alerte) ou avis prudent de l'API.
enum CompatibilityBadge: Hashable, Sendable, Identifiable {
    // L'aliment contient un allergène déclaré par l'utilisateur.
    case allergen(code: String)
    // Régime : porc (code `no_pork`, `halal` ou `kosher`), végétarien ou végan.
    case diet(kind: ConflictKind, code: String)
    case notice(CompatibilityNotice)

    var id: Self { self }

    // Conflits d'abord (dans l'ordre de l'API), puis les avis.
    static func badges(for compatibility: Compatibility) -> [CompatibilityBadge] {
        let conflicts = compatibility.conflicts.map { conflict -> CompatibilityBadge in
            conflict.kind == .allergen ? .allergen(code: conflict.code) : .diet(kind: conflict.kind, code: conflict.code)
        }
        return conflicts + compatibility.notices.map(CompatibilityBadge.notice)
    }

    var isAlert: Bool {
        if case .notice = self { return false }
        return true
    }

    var text: String {
        switch self {
        case .allergen(let code):
            let label = AllergenLabel.text(code: code)
            return String(localized: "\(label) · ton allergie", comment: "Badge : l'aliment contient un allergène du profil (« Arachides · ton allergie »).")
        case .diet(let kind, let code):
            return Self.dietText(kind: kind, code: code)
        case .notice(let notice):
            return Self.noticeText(notice)
        }
    }

    var chip: AllergenChipItem {
        AllergenChipItem(text: text, kind: isAlert ? .alert : .notice)
    }

    private static func dietText(kind: ConflictKind, code: String) -> String {
        switch kind {
        case .pork:
            switch code {
            case "halal":
                String(localized: "Porc · ton régime halal", comment: "Badge : l'aliment contient du porc, le profil est halal.")
            case "kosher":
                String(localized: "Porc · ton régime casher", comment: "Badge : l'aliment contient du porc, le profil est casher.")
            default:
                String(localized: "Porc · ton régime sans porc", comment: "Badge : l'aliment contient du porc, le profil est sans porc.")
            }
        case .vegetarian:
            String(localized: "Viande ou poisson · ton régime végétarien", comment: "Badge : l'aliment n'est pas végétarien, le profil l'est.")
        case .vegan:
            String(localized: "Produit animal · ton régime végan", comment: "Badge : l'aliment contient un produit animal, le profil est végan.")
        case .allergen:
            AllergenLabel.text(code: code)
        }
    }

    private static func noticeText(_ notice: CompatibilityNotice) -> String {
        switch notice {
        case .certificationUnknown:
            String(localized: "Certification non connue", comment: "Avis (RG21) : viande dont la certification halal ou casher n'est pas connue.")
        case .labelsNotVerified:
            String(localized: "Étiquettes non vérifiées", comment: "Avis (RG21) : les étiquettes de l'aliment ne sont pas vérifiées.")
        case .containsAlcohol:
            String(localized: "Contient de l'alcool", comment: "Avis : l'aliment contient de l'alcool.")
        }
    }
}

// Libellé d'une quantité en unités : l'unité seule pour 1 (« 1 tranche de pain de mie complet »),
// sinon le nombre devant le libellé entier (« 2 × 1 tranche de pain de mie complet »). Les libellés de la base
// n'ont pas de pluriel et peuvent porter un nombre (« 2 cuillères à soupe ») : cette forme reste juste sans accord.
enum PortionText {
    static func label(_ label: String, count: Decimal, locale: Locale = .autoupdatingCurrent) -> String {
        if (count - 1).isZero { return label }
        let number = count.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        return "\(number) × \(label)"
    }
}
