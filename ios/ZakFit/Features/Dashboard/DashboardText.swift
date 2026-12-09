import Foundation

// Textes des alertes et des conseils, composés par l'app à partir du code et des valeurs (RG49).
// Arrondis : kcal, grammes et pourcentages à l'unité, la moitié en s'éloignant de zéro, comme l'API.
// Une phrase par macro, pour l'accord en français (« de protéines », « de glucides », « de lipides »).
enum DashboardText {
    static func alert(_ alert: DashboardAlert) -> LocalizedStringResource {
        switch alert {
        case .calorieGoalExceeded(_, let excessKcal):
            let kcal = DashboardFormat.whole(excessKcal)
            return LocalizedStringResource("Objectif calorique dépassé de \(kcal) kcal", comment: "Alerte du tableau de bord : kcal au-delà de l'objectif du jour.")
        case .macroHigh(let macro, let percent):
            let value = DashboardFormat.whole(percent)
            return switch macro {
            case .protein: LocalizedStringResource("Protéines : \(value) % de ton objectif", comment: "Alerte du tableau de bord : macro au-dessus de 110 % de l'objectif.")
            case .carbs: LocalizedStringResource("Glucides : \(value) % de ton objectif", comment: "Alerte du tableau de bord : macro au-dessus de 110 % de l'objectif.")
            case .fat: LocalizedStringResource("Lipides : \(value) % de ton objectif", comment: "Alerte du tableau de bord : macro au-dessus de 110 % de l'objectif.")
            }
        case .macroLow(let macro, let percent):
            let value = DashboardFormat.whole(percent)
            return switch macro {
            case .protein: LocalizedStringResource("Protéines : seulement \(value) % de ton objectif", comment: "Alerte du soir du tableau de bord : macro sous 80 % de l'objectif.")
            case .carbs: LocalizedStringResource("Glucides : seulement \(value) % de ton objectif", comment: "Alerte du soir du tableau de bord : macro sous 80 % de l'objectif.")
            case .fat: LocalizedStringResource("Lipides : seulement \(value) % de ton objectif", comment: "Alerte du soir du tableau de bord : macro sous 80 % de l'objectif.")
            }
        }
    }

    static func missing(_ macro: Macro, grams: Decimal) -> LocalizedStringResource {
        let value = DashboardFormat.whole(grams)
        return switch macro {
        case .protein: LocalizedStringResource("Il te manque \(value) g de protéines", comment: "Conseil du soir du tableau de bord : grammes manquants pour l'objectif.")
        case .carbs: LocalizedStringResource("Il te manque \(value) g de glucides", comment: "Conseil du soir du tableau de bord : grammes manquants pour l'objectif.")
        case .fat: LocalizedStringResource("Il te manque \(value) g de lipides", comment: "Conseil du soir du tableau de bord : grammes manquants pour l'objectif.")
        }
    }

    // « 75 min de course à pied pour atteindre ton objectif · 726 kcal ». Sans nom (référentiel absent) : « d'activité ».
    static func activitySuggestion(minutes: Int, activityName: String?, kcal: Decimal?) -> LocalizedStringResource {
        let kcalText = kcal.map(DashboardFormat.whole)
        switch (activityName.map(lowercasedStart), kcalText) {
        case (let name?, let kcal?) where elides(name):
            return LocalizedStringResource("\(minutes) min d'\(name) pour atteindre ton objectif · \(kcal) kcal", comment: "Suggestion d'activité : minutes, activité, kcal estimées. Élision devant une voyelle (« d'elliptique »).")
        case (let name?, nil) where elides(name):
            return LocalizedStringResource("\(minutes) min d'\(name) pour atteindre ton objectif", comment: "Suggestion d'activité : minutes et activité. Élision devant une voyelle (« d'elliptique »).")
        case (let name?, let kcal?):
            return LocalizedStringResource("\(minutes) min de \(name) pour atteindre ton objectif · \(kcal) kcal", comment: "Suggestion d'activité : minutes, activité, kcal estimées.")
        case (let name?, nil):
            return LocalizedStringResource("\(minutes) min de \(name) pour atteindre ton objectif", comment: "Suggestion d'activité : minutes et activité.")
        case (nil, let kcal?):
            return LocalizedStringResource("\(minutes) min d'activité pour atteindre ton objectif · \(kcal) kcal", comment: "Suggestion d'activité sans nom d'activité : minutes, kcal estimées.")
        case (nil, nil):
            return LocalizedStringResource("\(minutes) min d'activité pour atteindre ton objectif", comment: "Suggestion d'activité sans nom d'activité : minutes.")
        }
    }

    // « de » devient « d' » devant une voyelle (relecture M1 : « d'elliptique »). Le h est laissé de côté :
    // muet ou aspiré, il ne se devine pas, et aucun type du référentiel n'en commence par un.
    static func elides(_ name: String) -> Bool {
        guard let first = name.first else { return false }
        let base = String(first).folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr")).lowercased()
        return "aeiouy".contains(base)
    }

    // « Course modérée » devient « course modérée » dans la phrase ; un sigle (« VTT ») reste tel quel.
    static func lowercasedStart(_ name: String) -> String {
        let characters = Array(name)
        guard let first = characters.first else { return name }
        if characters.count > 1, characters[1].isUppercase { return name }
        return first.lowercased() + String(characters.dropFirst())
    }
}

enum DashboardFormat {
    // Valeur arrondie à l'unité (.plain, comme l'API), au format de la langue : « 1 884 », « 63 ».
    // Même règle que les kcal de l'onglet Repas, appliquée aussi aux grammes et aux pourcentages des titres.
    static func whole(_ value: Decimal) -> String {
        NutritionFormat.kcal(value)
    }

    // Pourcentage arrondi à l'unité, pour les anneaux.
    static func percent(_ value: Decimal) -> Int {
        NSDecimalNumber(decimal: value.rounded(scale: 0)).intValue
    }

    static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }
}
